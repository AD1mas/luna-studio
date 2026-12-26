import 'dart:convert';
import 'dart:math';

import '../music/book.dart';
import '../music/music.dart';

typedef Json = Map<String, dynamic>;
String newId() =>
    base64Url.encode(List.generate(18, (_) => _random.nextInt(256)));
final _random = Random.secure();
Song decodeSong(Json data) => Song(
  data['title'],
  data['body'],
  data['memo'],
  bpm: data['bpm'] as int?,
  shift: data['shift'] ?? 0,
  meterNumerator: data['meterNumerator'] ?? 4,
  meterDenominator: data['meterDenominator'] ?? 4,
  rhythmType: data['rhythmType'] ?? 'strum',
  genre: data['genre'] as String?,
  keyRoot: data['keyRoot'] as int?,
  keyMode: data['keyMode'] == null
      ? null
      : MusicalMode.values.byName(data['keyMode'] as String),
  rhythmPattern: List<String>.from(data['rhythmPattern'] ?? const []),
  sectionRhythms: Map<String, dynamic>.from(data['sectionRhythms'] ?? const {}),
  segments: data['segments'] == null
      ? null
      : Map<String, dynamic>.from(data['segments'] as Map),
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
  bool trash, private, legacy, cloudTrash;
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
    this.cloudTrash = false,
    this.folder = '',
  }) : id = id ?? newId();
  bool get dirty => base == null || signature(song) != signature(base!);
  bool get pending => !private && (dirty || trash != cloudTrash);
  void remember(Song old) {
    if (history.isEmpty || signature(history.first) != signature(old))
      history.insert(0, cloneSong(old));
    if (history.length > 8) history.removeLast();
  }

  void accept(Song next, int revision, {bool? trash}) {
    if (signature(song) != signature(next)) remember(song);
    song = cloneSong(next);
    if (trash != null) {
      cloudTrash = trash;
      this.trash = trash;
    }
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
    'cloudTrash': cloudTrash,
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
          cloudTrash: j['cloudTrash'] ?? false,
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
  final draftTrash = <String, Song>{};
  final notes = <String, List<String>>{};

  void discardDraft(String id, {Song? snapshot}) {
    final discarded = snapshot ?? drafts[id];
    drafts.remove(id);
    if (discarded != null) draftTrash[id] = cloneSong(discarded);
  }

  Song? restoreDraft(String id) {
    final restored = draftTrash.remove(id);
    if (restored == null) return null;
    drafts[id] = cloneSong(restored);
    return restored;
  }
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
    'draftTrash': draftTrash,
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
    (j['drafts'] as Json? ?? const <String, dynamic>{}).forEach(
      (k, v) => drafts[k] = decodeSong(v),
    );
    (j['draftTrash'] as Json? ?? const <String, dynamic>{}).forEach(
      (k, v) => draftTrash[k] = decodeSong(v),
    );
    (j['notes'] as Json).forEach((k, v) => notes[k] = List<String>.from(v));
  }
}
