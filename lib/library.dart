import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'book.dart';
import 'offline.dart';
import 'vault_native.dart' if (dart.library.js_interop) 'vault_web.dart';

typedef Json = Map<String, dynamic>;
String newId() =>
    base64Url.encode(List.generate(18, (_) => _random.nextInt(256)));
final _random = Random.secure();
Song decodeSong(Json data) => Song(
  data['title'],
  data['body'],
  data['memo'],
  bpm: data['bpm'] ?? 84,
  shift: data['shift'] ?? 0,
  meterNumerator: data['meterNumerator'] ?? 4,
  meterDenominator: data['meterDenominator'] ?? 4,
  rhythmType: data['rhythmType'] ?? 'strum',
  rhythmPattern: List<String>.from(data['rhythmPattern'] ?? const []),
  sectionRhythms: Map<String, dynamic>.from(data['sectionRhythms'] ?? const {}),
);
Song cloneSong(Song song) => decodeSong(song.toJson());
String signature(Song song) => jsonEncode(song);

class Folder {
  String id;
  String name;
  String? parentId;
  int order;
  bool trash;
  Folder({
    String? id,
    required this.name,
    this.parentId,
    this.order = 0,
    this.trash = false,
  }) : id = id ?? newId();
  Json toJson({bool includeTrash = true}) => {
    'id': id,
    'name': name,
    'parentId': parentId,
    'order': order,
    if (includeTrash) 'trash': trash,
  };
  factory Folder.from(Json data) => Folder(
    id: data['id'],
    name: data['name'],
    parentId: data['parentId'],
    order: data['order'] ?? 0,
    trash: data['trash'] ?? false,
  );
}

class Track {
  String id;
  Song song;
  Song? base;
  int rev, checked, lastOpened;
  bool trash, private, legacy;
  String folder;
  String issue = '';
  List<Song> history = [];
  final fingers = <String, List<int>>{};
  Track(
    this.song, {
    String? id,
    this.rev = 0,
    this.checked = 0,
    this.lastOpened = 0,
    this.trash = false,
    this.private = false,
    this.legacy = false,
    this.folder = '',
  }) : id = id ?? newId();
  bool get dirty => base == null || signature(song) != signature(base!);
  bool get pending => !trash && !private && dirty;
  void remember(Song old) {
    if (history.isEmpty || signature(history.first) != signature(old))
      history.insert(0, cloneSong(old));
    if (history.length > 8) history.removeLast();
  }

  void accept(Song next, int revision) {
    if (signature(song) != signature(next)) remember(song);
    song = cloneSong(next);
    base = cloneSong(next);
    rev = revision;
    legacy = false;
    issue = '';
    checked = DateTime.now().millisecondsSinceEpoch;
  }

  Json toJson() => {
    'id': id,
    'song': song,
    'base': base,
    'rev': rev,
    'checked': checked,
    'lastOpened': lastOpened,
    'issue': issue,
    'trash': trash,
    'private': private,
    'legacy': legacy,
    'folder': folder,
    'history': history,
    'fingers': fingers,
  };
  factory Track.from(Json j) =>
      Track(
          decodeSong(j['song']),
          id: j['id'],
          rev: j['rev'],
          checked: j['checked'],
          lastOpened: j['lastOpened'] ?? 0,
          trash: j['trash'],
          private: j['private'],
          legacy: j['legacy'],
          folder: j['folder'] ?? '',
        )
        ..fingers.addAll({
          for (final e in ((j['fingers'] ?? {}) as Map).entries)
            e.key as String: List<int>.from(e.value),
        })
        ..issue = j['issue'] ?? ''
        ..base = j['base'] == null ? null : decodeSong(j['base'])
        ..history = [for (final item in j['history']) decodeSong(item)];
}

String folderSnapshotSignature(Json snapshot) {
  final folders = [
    for (final raw in (snapshot['folders'] as List? ?? const []))
      Map<String, dynamic>.from(raw as Map),
  ]..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
  final assignments = Map<String, dynamic>.from(
    snapshot['assignments'] ?? const {},
  );
  final sortedAssignments = <String, dynamic>{
    for (final key in (assignments.keys.toList()..sort()))
      key: assignments[key],
  };
  return jsonEncode({'folders': folders, 'assignments': sortedAssignments});
}

class Library {
  String name = '';
  bool afterSave = false;
  bool muted = false;
  bool flatView = false;
  bool migratedFolders = false;
  int folderRev = 0;
  String folderBase = '';
  final removed = <String, int>{};
  final folders = <Folder>[];

  Folder? folderById(String? id) {
    if (id == null) return null;
    for (final folder in folders) {
      if (folder.id == id) return folder;
    }
    return null;
  }

  List<Folder> childrenOf(String? parentId) =>
      folders.where((folder) => folder.parentId == parentId).toList()..sort(
        (a, b) => a.order != b.order
            ? a.order.compareTo(b.order)
            : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );

  List<Folder> descendantsOf(String id) {
    final result = <Folder>[];
    void visit(String parent) {
      for (final child in childrenOf(parent)) {
        result.add(child);
        visit(child.id);
      }
    }

    visit(id);
    return result;
  }

  bool isFolderTrashed(String? id) {
    var current = folderById(id);
    final seen = <String>{};
    while (current != null && seen.add(current.id)) {
      if (current.trash) return true;
      current = folderById(current.parentId);
    }
    return false;
  }

  List<Folder> folderTree(String id) => [folderById(id)!, ...descendantsOf(id)];

  String folderPath(String id) {
    final names = <String>[];
    var current = folderById(id);
    final seen = <String>{};
    while (current != null && seen.add(current.id)) {
      names.insert(0, current.name);
      current = folderById(current.parentId);
    }
    return names.join(' / ');
  }

  bool canMoveFolder(String id, String? parentId) {
    final moving = folderById(id);
    if (moving == null || id == parentId) return false;
    if (parentId != null && folderById(parentId) == null) return false;
    if (parentId != null &&
        descendantsOf(id).any((folder) => folder.id == parentId)) {
      return false;
    }
    return !childrenOf(parentId).any(
      (other) =>
          other.id != id &&
          other.name.toLowerCase() == moving.name.toLowerCase(),
    );
  }

  Folder createFolder(String name, {String? parentId}) {
    if (parentId != null && folderById(parentId) == null)
      throw ArgumentError.value(parentId, 'parentId');
    if (childrenOf(
      parentId,
    ).any((folder) => folder.name.toLowerCase() == name.toLowerCase()))
      throw StateError('duplicate-folder');
    final nextOrder = childrenOf(parentId).fold<int>(
      0,
      (next, folder) => folder.order >= next ? folder.order + 1 : next,
    );
    final folder = Folder(name: name, parentId: parentId, order: nextOrder);
    folders.add(folder);
    return folder;
  }

  void renameFolder(String id, String name) {
    final folder = folderById(id);
    if (folder == null) throw ArgumentError.value(id, 'id');
    if (childrenOf(folder.parentId).any(
      (other) =>
          other.id != id && other.name.toLowerCase() == name.toLowerCase(),
    ))
      throw StateError('duplicate-folder');
    folder.name = name;
  }

  void moveFolder(String id, String? parentId) {
    if (!canMoveFolder(id, parentId)) throw StateError('folder-cycle');
    final folder = folderById(id)!;
    folder.parentId = parentId;
    folder.order = childrenOf(parentId)
        .where((other) => other.id != id)
        .fold<int>(
          0,
          (next, other) => other.order >= next ? other.order + 1 : next,
        );
  }

  void reorderFolders(String? parentId, int oldIndex, int newIndex) {
    final siblings = childrenOf(parentId);
    if (oldIndex < 0 || oldIndex >= siblings.length) return;
    if (newIndex < 0) newIndex = 0;
    if (newIndex > siblings.length) newIndex = siblings.length;
    final moved = siblings.removeAt(oldIndex);
    if (oldIndex < newIndex) newIndex--;
    siblings.insert(newIndex, moved);
    for (var index = 0; index < siblings.length; index++) {
      siblings[index].order = index;
    }
  }

  void removeFolderTree(String id) {
    final ids = {id, ...descendantsOf(id).map((folder) => folder.id)};
    folders.removeWhere((folder) => ids.contains(folder.id));
    for (final track in tracks) {
      if (ids.contains(track.folder)) track.folder = '';
    }
  }

  void purge(Track t) {
    if (!t.trash || !tracks.remove(t)) return;
    removed[t.id] = t.rev;
  }

  Track? match(Song song, {Track? except}) {
    final key = signature(song);
    for (final t in tracks) {
      if (t != except && signature(t.song) == key) return t;
    }
    return null;
  }

  final tracks = <Track>[];
  final drafts = <String, Song>{};
  final notes = <String, List<String>>{};
  List<Track> get active =>
      tracks.where((t) => !t.trash && !isFolderTrashed(t.folder)).toList();
  List<Track> get trashTracks =>
      tracks.where((t) => t.trash || isFolderTrashed(t.folder)).toList();
  int get trashCount =>
      trashTracks.length + folders.where((f) => f.trash).length;
  int get pending => tracks.where((t) => t.pending).length;
  void migrate(Iterable<Song> songs) {
    final seen = tracks.map((t) => signature(t.song)).toSet();
    for (final song in songs) {
      if (seen.add(signature(song))) tracks.add(Track(song, legacy: true));
    }
  }

  Json folderSnapshot() => {
    // Recycle-bin state is local to this device and is never synchronized.
    'folders': [
      for (final folder in folders) folder.toJson(includeTrash: false),
    ],
    'assignments': {
      for (final track in tracks)
        if (track.folder.isNotEmpty) track.id: track.folder,
    },
  };

  void restoreFolderAssignmentsForNewTracks(Set<String> knownTrackIds) {
    if (folderBase.isEmpty) return;
    final base = jsonDecode(folderBase) as Json;
    final assignments = Map<String, dynamic>.from(
      base['assignments'] ?? const {},
    );
    for (final track in tracks) {
      if (knownTrackIds.contains(track.id)) continue;
      final folderId = assignments[track.id] as String?;
      if (folderId != null && folderById(folderId) != null) {
        track.folder = folderId;
      }
    }
  }

  void applyFolderSnapshot(Json snapshot) {
    final localTrash = {
      for (final folder in folders)
        if (folder.trash) folder.id,
    };
    folders
      ..clear()
      ..addAll([
        for (final raw in (snapshot['folders'] as List? ?? const []))
          Folder.from(Map<String, dynamic>.from(raw))
            ..trash = localTrash.contains(raw['id']),
      ]);
    final assignments = Map<String, dynamic>.from(
      snapshot['assignments'] ?? const {},
    );
    for (final track in tracks) {
      if (assignments.containsKey(track.id)) {
        final folderId = assignments[track.id] as String?;
        track.folder = folderId != null && folderById(folderId) != null
            ? folderId
            : '';
      } else if (track.folder.isNotEmpty && folderById(track.folder) == null) {
        track.folder = '';
      }
    }
  }

  Json toJson() => {
    'removed': removed,
    'folders': folders,
    'folderRev': folderRev,
    'folderBase': folderBase,
    'muted': muted,
    'flatView': flatView,
    'tracks': tracks,
    'name': name,
    'afterSave': afterSave,
    'drafts': drafts,
    'notes': notes,
  };
  Library();
  Library.from(Json j) {
    removed.addAll(Map<String, int>.from(j['removed'] ?? {}));
    folderRev = j['folderRev'] ?? 0;
    folderBase = j['folderBase'] ?? '';
    final rawFolders = List.from(j['folders'] ?? const []);
    migratedFolders = rawFolders.any((raw) => raw is String);
    final legacyFolderIds = <String, String>{};
    for (final raw in rawFolders) {
      if (raw is String) {
        final folder = Folder(name: raw, order: folders.length);
        folders.add(folder);
        legacyFolderIds[raw] = folder.id;
      } else if (raw is Map) {
        folders.add(Folder.from(Map<String, dynamic>.from(raw)));
      }
    }
    muted = j['muted'] ?? false;
    flatView = j['flatView'] ?? false;
    name = j['name'] ?? '';
    afterSave = j['afterSave'] ?? false;
    for (final raw in j['tracks']) {
      final track = Track.from(raw);
      track.folder = legacyFolderIds[track.folder] ?? track.folder;
      if (track.folder.isNotEmpty && folderById(track.folder) == null) {
        final legacy = folders.where((folder) => folder.name == track.folder);
        if (legacy.isNotEmpty) {
          track.folder = legacy.first.id;
          migratedFolders = true;
        } else {
          track.folder = createFolder(track.folder).id;
          migratedFolders = true;
        }
      }
      tracks.add(track);
    }
    (j['drafts'] as Json).forEach((k, v) => drafts[k] = decodeSong(v));
    (j['notes'] as Json).forEach((k, v) => notes[k] = List<String>.from(v));
  }
}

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
  _last = await readVault();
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
