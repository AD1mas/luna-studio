import '../music/book.dart';
import '../library/models.dart';

class Remote {
  final String id;
  final Song song;
  final int rev;
  final bool trash;
  Remote(this.id, this.song, this.rev, {this.trash = false});
}

abstract interface class Transport {
  Future<List<Remote>> fetch(String? id);
  Future<Set<String>> deleted();
  Future<Remote> push(String id, Song song, int expected, [bool trash = false]);
  Future<void> purge(String id, int expected);
}

enum Decision { local, remote, both, skip }

typedef Resolve = Future<Decision> Function(Song local, Song cloud);

class SyncResult {
  int sent = 0, received = 0, skipped = 0, deleted = 0;
  String get message =>
      'Надіслано $sent · Отримано $received'
      '${deleted == 0 ? '' : ' · Видалено $deleted'}'
      '${skipped == 0 ? '' : ' · Відкладено $skipped'}';
}

Future<SyncResult> reconcile(
  Library lib,
  Transport store,
  Resolve resolve, {
  Track? only,
}) async {
  final result = SyncResult();
  final full = only == null || only.legacy;
  final targets = only == null
      ? lib.tracks.where((t) => !t.private).toList()
      : [only];
  if (only != null && (only.trash || only.private)) {
    throw StateError('excluded');
  }

  // Tombstones are checked before any import or upload. A stale offline
  // device must never recreate a permanently deleted song.
  final deleted = await store.deleted();
  for (final id in deleted) {
    lib.tracks.removeWhere((track) => track.id == id);
    lib.removed.remove(id);
  }

  var docs = await store.fetch(full ? null : only.id);
  final byId = {for (final doc in docs) doc.id: doc};

  // Local permanent deletions are queued in Library.removed and are applied
  // to Firestore on the next successful full sync.
  if (full) {
    for (final entry in lib.removed.entries.toList()) {
      if (deleted.contains(entry.key)) {
        lib.removed.remove(entry.key);
        continue;
      }
      final remote = byId[entry.key];
      await store.purge(entry.key, remote?.rev ?? 0);
      deleted.add(entry.key);
      lib.removed.remove(entry.key);
      result.deleted++;
    }
  }

  docs = docs.where((r) => !deleted.contains(r.id)).toList();
  final liveById = {for (final doc in docs) doc.id: doc};
  final known = lib.tracks.map((t) => t.id).toSet();

  // Adopt only exact matches without an established remote identity.
  for (final t in targets.where((t) => t.rev == 0 && !liveById.containsKey(t.id))) {
    for (final r in docs) {
      if (!known.contains(r.id) && signature(r.song) == signature(t.song)) {
        known.add(r.id);
        t.id = r.id;
        t.accept(t.song, r.rev);
        t.cloudTrash = r.trash;
        break;
      }
    }
  }

  if (only == null) {
    for (final r in docs.where((r) => !known.contains(r.id))) {
      if (lib.match(r.song) != null) continue;
      lib.tracks.add(
        Track(cloneSong(r.song), id: r.id, trash: r.trash)
          ..accept(r.song, r.rev, trash: r.trash),
      );
      result.received++;
    }
  }

  for (final t in targets) {
    if (!lib.tracks.contains(t) || deleted.contains(t.id)) continue;
    final r = liveById[t.id];
    if (r == null && t.rev > 0) {
      t.issue = 'Немає у хмарі';
      result.skipped++;
      continue;
    }

    if (r != null) {
      final localTrashWanted = t.trash;
      final localTrashChanged = t.trash != t.cloudTrash;
      final remoteTrashChanged = r.trash != t.cloudTrash;
      final localSongChanged = signature(t.song) != signature(r.song);
      final remoteSongUnchanged = t.base == null
          ? signature(t.song) == signature(r.song)
          : signature(t.base!) == signature(r.song);

      if (!t.dirty) {
        // Adopt remote song edits without discarding a local trash/restore
        // action that has not reached Firestore yet.
        t.accept(r.song, r.rev, trash: r.trash);
        if (localTrashChanged && localTrashWanted != r.trash) {
          t.trash = localTrashWanted;
        } else {
          if (localSongChanged) result.received++;
          continue;
        }
      } else {
        if (remoteTrashChanged && !localTrashChanged) {
          t.trash = r.trash;
          t.cloudTrash = r.trash;
        } else if (remoteTrashChanged &&
            localTrashChanged &&
            t.trash == r.trash) {
          t.cloudTrash = r.trash;
        }
        if (remoteTrashChanged && remoteSongUnchanged) {
          // Only the trash metadata changed remotely. Preserve local edits
          // and advance the expected revision before pushing them.
          t.rev = r.rev;
        }
      }

      if (signature(t.song) == signature(r.song) && !localTrashChanged) {
        t.accept(r.song, r.rev, trash: r.trash);
        continue;
      }
      if (t.dirty && r.rev != t.rev) {
        final choice = await resolve(t.song, r.song);
        if (choice == Decision.skip) {
          t.issue = 'Конфлікт';
          result.skipped++;
          continue;
        }
        if (choice == Decision.remote || choice == Decision.both) {
          if (choice == Decision.both) {
            final extra = Track(cloneSong(t.song), trash: t.trash);
            lib.tracks.add(extra);
            t.accept(r.song, r.rev, trash: r.trash);
            result.received++;
            final saved = await store.push(extra.id, extra.song, 0, extra.trash);
            extra.accept(saved.song, saved.rev, trash: saved.trash);
            result.sent++;
          } else {
            t.accept(r.song, r.rev, trash: r.trash);
            result.received++;
          }
          continue;
        }
        t.remember(r.song);
      }
    }

    final written = await store.push(t.id, t.song, r?.rev ?? 0, t.trash);
    t.accept(written.song, written.rev, trash: written.trash);
    result.sent++;
  }
  return result;
}
