import '../music/book.dart';
import '../library/vault.dart';
import '../library/models.dart';

class Remote {
  final String id;
  final Song song;
  final int rev;
  Remote(this.id, this.song, this.rev);
}

abstract interface class Transport {
  Future<List<Remote>> fetch(String? id);
  Future<Remote> push(String id, Song song, int expected);
}

enum Decision { local, remote, both, skip }

typedef Resolve = Future<Decision> Function(Song local, Song cloud);

class SyncResult {
  int sent = 0, received = 0, skipped = 0;
  String get message =>
      'Надіслано $sent · Отримано $received${skipped == 0 ? '' : ' · Відкладено $skipped'}';
}

Future<SyncResult> reconcile(
  Library lib,
  Transport store,
  Resolve resolve, {
  Track? only,
}) async {
  final result = SyncResult();
  final targets = only == null
      ? lib.active.where((t) => !t.private).toList()
      : [only];
  if (only != null && (only.trash || only.private))
    throw StateError('excluded');
  final full = only == null || only.legacy;
  final docs = (await store.fetch(full ? null : only.id))
      .where(
        (r) => !lib.removed.containsKey(r.id) || r.rev > lib.removed[r.id]!,
      )
      .toList();
  final byId = {for (final doc in docs) doc.id: doc};
  final known = lib.tracks.map((t) => t.id).toSet();
  // Adopt only exact matches without an established remote identity.
  for (final t in targets.where((t) => t.rev == 0 && !byId.containsKey(t.id))) {
    for (final r in docs) {
      if (!known.contains(r.id) && signature(r.song) == signature(t.song)) {
        known.add(r.id);
        t.id = r.id;
        break;
      }
    }
  }
  if (only == null) {
    for (final r in docs.where((r) => !known.contains(r.id))) {
      if (lib.match(r.song) != null) continue;
      lib.tracks.add(Track(cloneSong(r.song), id: r.id)..accept(r.song, r.rev));
      result.received++;
    }
  }
  for (final t in targets) {
    final r = byId[t.id];
    if (r == null && t.rev > 0) {
      t.issue = 'Немає у хмарі';
      result.skipped++;
      continue;
    }
    if (r != null) {
      if (signature(t.song) == signature(r.song)) {
        t.accept(r.song, r.rev);
        continue;
      }
      if (!t.dirty) {
        t.accept(r.song, r.rev);
        result.received++;
        continue;
      }
      if (r.rev != t.rev) {
        final choice = await resolve(t.song, r.song);
        if (choice == Decision.skip) {
          t.issue = 'Конфлікт';
          result.skipped++;
          continue;
        }
        if (choice == Decision.remote || choice == Decision.both) {
          if (choice == Decision.both) {
            final extra = Track(cloneSong(t.song));
            lib.tracks.add(extra);
            t.accept(r.song, r.rev);
            result.received++;
            final saved = await store.push(extra.id, extra.song, 0);
            extra.accept(saved.song, saved.rev);
            result.sent++;
          } else {
            t.accept(r.song, r.rev);
            result.received++;
          }
          continue;
        }
        t.remember(r.song);
      }
    }
    final written = await store.push(t.id, t.song, r?.rev ?? 0);
    t.accept(written.song, written.rev);
    result.sent++;
  }
  return result;
}
