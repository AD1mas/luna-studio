import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../music/book.dart';
import '../core/storage/offline.dart';
import '../core/storage/vault_native.dart'
    if (dart.library.js_interop) '../core/storage/vault_web.dart';
import 'models.dart';

class Vault {
  String uid = '';
  final accounts = <String, Library>{};
  Library get current => accounts.putIfAbsent(uid, Library.new);
  Vault();
  Vault.from(String raw) {
    final j = jsonDecode(raw);
    if (j['version'] != 3) throw const FormatException();
    uid = j['uid'];
    (j['accounts'] as Json).forEach((k, v) => accounts[k] = Library.from(v));
  }
  void login(String id, String label) {
    if (id.isEmpty) throw ArgumentError();
    final guest = accounts.remove('');
    uid = id;
    final dest = current;
    dest.name = label;
    if (guest != null) {
      final folderIds = <String, String>{};
      final pendingFolders = [...guest.folders];
      while (pendingFolders.isNotEmpty) {
        final ready = pendingFolders
            .where(
              (folder) =>
                  folder.parentId == null ||
                  folderIds.containsKey(folder.parentId),
            )
            .toList();
        if (ready.isEmpty) break;
        for (final folder in ready) {
          final parent = folder.parentId == null
              ? null
              : folderIds[folder.parentId];
          final existing = dest
              .childrenOf(parent)
              .where(
                (candidate) =>
                    candidate.name.toLowerCase() == folder.name.toLowerCase(),
              );
          final target = existing.isEmpty
              ? (dest.createFolder(folder.name, parentId: parent)
                  ..trash = folder.trash)
              : existing.first;
          folderIds[folder.id] = target.id;
          pendingFolders.remove(folder);
        }
      }
      for (final track in guest.tracks) {
        if (track.folder.isNotEmpty)
          track.folder = folderIds[track.folder] ?? '';
        final same = dest.match(track.song);
        if (same == null ||
            track.history.isNotEmpty ||
            track.fingers.isNotEmpty ||
            track.private != same.private ||
            track.trash != same.trash) {
          dest.tracks.add(track);
        } else if (same.folder.isEmpty && track.folder.isNotEmpty) {
          same.folder = track.folder;
        }
      }
      dest.drafts.addAll(guest.drafts);
      dest.draftTrash.addAll(guest.draftTrash);
      guest.notes.forEach(
        (k, v) => dest.notes.putIfAbsent(k, () => []).addAll(v),
      );
    }
  }

  String encode() =>
      jsonEncode({'version': 3, 'uid': uid, 'accounts': accounts});
}

final session = ValueNotifier(0);
Vault vault = Vault();
Library get libraryData => vault.current;
String _last = '';
Future<void> _tail = Future.value();
bool stale = false;
Future<void> commit() {
  final data = vault.encode();
  final next = _tail.then((_) async {
    if (stale || !await writeVault(_last, data)) {
      stale = true;
      throw StateError('stale');
    }
    _last = data;
  });
  _tail = next.catchError((Object _) {});
  return next;
}

Future<void> loadVault() async {
  // Reconcile the in-memory compare-and-swap token with persisted storage
  // before loading. This also recovers cleanly after a previous stale write.
  await _tail;
  _last = await readVault();
  stale = false;
  if (_last.isNotEmpty) {
    vault = Vault.from(_last);
    if (vault.accounts.values.any((account) => account.migratedFolders)) {
      await commit();
    }
    return;
  }
  final db = SharedPreferencesAsync();
  final cached = await OfflineBook.load();
  if (cached != null)
    vault.accounts.putIfAbsent(cached.uid, Library.new).migrate(cached.songs);
  final local = deviceSongs(await db.getString('luna1'));
  for (final song in local) {
    vault.current.tracks.add(Track(song, legacy: true));
  }
  for (final key in ['stories', 'worlds', 'ideas']) {
    final raw = await db.getString('notebook.$key');
    if (raw != null)
      vault.current.notes[key] = List<String>.from(jsonDecode(raw));
  }
  await commit();
}
