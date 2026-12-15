import '../library/vault.dart';
import '../library/models.dart';

enum ExplorerOperationFailure {
  destinationTrashed,
  invalidFolderMove,
  saveFailed,
}

class ExplorerOperationResult {
  final ExplorerOperationFailure? failure;

  const ExplorerOperationResult.success() : failure = null;
  const ExplorerOperationResult.failed(this.failure);

  bool get ok => failure == null;
}

class ExplorerOperations {
  final Library library;
  final Future<bool> Function() persist;
  final Future<bool> Function(Track track, bool toTrash) onMoveTrack;

  const ExplorerOperations({
    required this.library,
    required this.persist,
    required this.onMoveTrack,
  });

  bool get hasTrash {
    final roots = library.folders.any(
      (folder) => folder.trash && !library.isFolderTrashed(folder.parentId),
    );
    final separateTracks = library.tracks.any(
      (track) => track.trash && !library.isFolderTrashed(track.folder),
    );
    return roots || separateTracks;
  }

  List<Track> findFolderDuplicates(Folder item) {
    final ids = {item.id, ...library.descendantsOf(item.id).map((f) => f.id)};
    final duplicates = <Track>[];
    final activeSignatures = library.active
        .map((candidate) => signature(candidate.song))
        .toSet();
    final seenInsideTree = <String>{};
    for (final track in library.tracks.where(
      (track) => ids.contains(track.folder) && !track.trash,
    )) {
      final key = signature(track.song);
      final alreadyInLibrary = activeSignatures.contains(key);
      final repeatedInsideTree = !seenInsideTree.add(key);
      if (alreadyInLibrary || repeatedInsideTree) duplicates.add(track);
    }
    return duplicates;
  }

  Future<bool> setFolderTrash(Folder item, bool trash) async {
    final tree = library.folderTree(item.id);
    final old = {for (final folder in tree) folder.id: folder.trash};
    for (final folder in tree) {
      folder.trash = trash;
    }
    if (await persist()) return true;
    for (final folder in tree) {
      folder.trash = old[folder.id] ?? false;
    }
    return false;
  }

  Future<bool> restoreFolder(
    Folder item, {
    required Set<String> keepInBin,
  }) async {
    final tree = library.folderTree(item.id);
    final ids = tree.map((folder) => folder.id).toSet();
    final old = {for (final folder in tree) folder.id: folder.trash};
    final affectedTracks = library.tracks
        .where((track) => ids.contains(track.folder))
        .toList();
    final oldTrackTrash = {
      for (final track in affectedTracks) track.id: track.trash,
    };
    final oldParent = item.parentId;
    if (oldParent != null && library.isFolderTrashed(oldParent)) {
      item.parentId = null;
    }
    for (final folder in tree) {
      folder.trash = false;
    }
    for (final track in affectedTracks) {
      if (keepInBin.contains(track.id)) track.trash = true;
    }
    if (await persist()) return true;

    item.parentId = oldParent;
    for (final folder in tree) {
      folder.trash = old[folder.id] ?? true;
    }
    for (final track in affectedTracks) {
      track.trash = oldTrackTrash[track.id] ?? false;
    }
    return false;
  }

  Future<bool> purgeFolder(Folder item) async {
    final ids = {item.id, ...library.descendantsOf(item.id).map((f) => f.id)};
    final oldFolders = [...library.folders];
    final oldTracks = [...library.tracks];
    final oldTrackTrash = {
      for (final track in oldTracks) track.id: track.trash,
    };
    final oldRemoved = Map<String, int>.from(library.removed);

    for (final track
        in library.tracks
            .where((track) => ids.contains(track.folder))
            .toList()) {
      track.trash = true;
      library.purge(track);
    }
    library.folders.removeWhere((folder) => ids.contains(folder.id));
    if (await persist()) return true;

    library.folders
      ..clear()
      ..addAll(oldFolders);
    library.tracks
      ..clear()
      ..addAll(oldTracks);
    for (final track in oldTracks) {
      track.trash = oldTrackTrash[track.id] ?? false;
    }
    library.removed
      ..clear()
      ..addAll(oldRemoved);
    return false;
  }

  Future<bool> purgeTrack(Track track) async {
    final oldTracks = [...library.tracks];
    final oldRemoved = Map<String, int>.from(library.removed);
    final oldTrash = track.trash;
    track.trash = true;
    library.purge(track);
    if (await persist()) return true;

    library.tracks
      ..clear()
      ..addAll(oldTracks);
    track.trash = oldTrash;
    library.removed
      ..clear()
      ..addAll(oldRemoved);
    return false;
  }

  Future<ExplorerOperationResult> moveFolder(
    Folder folder, {
    required String? targetFolder,
    required Set<String> keepInBin,
  }) async {
    final tree = library.folderTree(folder.id);
    final ids = tree.map((item) => item.id).toSet();
    final oldTrash = {for (final item in tree) item.id: item.trash};
    final affectedTracks = library.tracks
        .where((track) => ids.contains(track.folder))
        .toList();
    final oldTrackTrash = {
      for (final track in affectedTracks) track.id: track.trash,
    };
    final oldParent = folder.parentId;
    final oldOrder = folder.order;

    void rollback() {
      folder.parentId = oldParent;
      folder.order = oldOrder;
      for (final item in tree) {
        item.trash = oldTrash[item.id] ?? false;
      }
      for (final track in affectedTracks) {
        track.trash = oldTrackTrash[track.id] ?? false;
      }
    }

    if (folder.trash) {
      for (final item in tree) {
        item.trash = false;
      }
      for (final track in affectedTracks) {
        if (keepInBin.contains(track.id)) track.trash = true;
      }
    }
    if (targetFolder != null && library.isFolderTrashed(targetFolder)) {
      rollback();
      return const ExplorerOperationResult.failed(
        ExplorerOperationFailure.destinationTrashed,
      );
    }
    if (!library.canMoveFolder(folder.id, targetFolder)) {
      rollback();
      return const ExplorerOperationResult.failed(
        ExplorerOperationFailure.invalidFolderMove,
      );
    }
    library.moveFolder(folder.id, targetFolder);
    if (!await persist()) {
      rollback();
      return const ExplorerOperationResult.failed(
        ExplorerOperationFailure.saveFailed,
      );
    }
    return const ExplorerOperationResult.success();
  }

  Future<ExplorerOperationResult> moveTrack(
    Track track, {
    required String? targetFolder,
    bool toTrash = false,
  }) async {
    final oldFolder = track.folder;
    final oldTrash = track.trash;
    final wasDeleted = track.trash || library.isFolderTrashed(oldFolder);

    if (!toTrash &&
        targetFolder != null &&
        library.isFolderTrashed(targetFolder)) {
      return const ExplorerOperationResult.failed(
        ExplorerOperationFailure.destinationTrashed,
      );
    }
    if (!toTrash) track.folder = targetFolder ?? '';

    if (toTrash || wasDeleted) {
      if (wasDeleted && !toTrash) track.trash = true;
      bool saved;
      try {
        saved = await onMoveTrack(track, toTrash ? true : false);
      } catch (_) {
        saved = false;
      }
      if (!saved) {
        track.folder = oldFolder;
        track.trash = oldTrash;
        return const ExplorerOperationResult.failed(
          ExplorerOperationFailure.saveFailed,
        );
      }
      return const ExplorerOperationResult.success();
    }

    if (oldFolder == track.folder) {
      return const ExplorerOperationResult.success();
    }
    if (!await persist()) {
      track.folder = oldFolder;
      track.trash = oldTrash;
      return const ExplorerOperationResult.failed(
        ExplorerOperationFailure.saveFailed,
      );
    }
    return const ExplorerOperationResult.success();
  }

  Future<bool> clearTrash() async {
    final roots = library.folders
        .where(
          (folder) => folder.trash && !library.isFolderTrashed(folder.parentId),
        )
        .toList();
    final separateTracks = library.tracks
        .where((track) => track.trash && !library.isFolderTrashed(track.folder))
        .toList();
    if (roots.isEmpty && separateTracks.isEmpty) return true;

    final oldFolders = [...library.folders];
    final oldTracks = [...library.tracks];
    final oldTrackTrash = {
      for (final track in oldTracks) track.id: track.trash,
    };
    final oldRemoved = Map<String, int>.from(library.removed);
    final ids = <String>{};
    for (final root in roots) {
      ids.addAll([root.id, ...library.descendantsOf(root.id).map((f) => f.id)]);
    }
    final separateTrackIds = separateTracks.map((track) => track.id).toSet();
    final affected = library.tracks
        .where(
          (track) =>
              separateTrackIds.contains(track.id) || ids.contains(track.folder),
        )
        .toList();
    for (final track in affected) {
      track.trash = true;
      library.purge(track);
    }
    library.folders.removeWhere((folder) => ids.contains(folder.id));
    if (await persist()) return true;

    library.folders
      ..clear()
      ..addAll(oldFolders);
    library.tracks
      ..clear()
      ..addAll(oldTracks);
    for (final track in oldTracks) {
      track.trash = oldTrackTrash[track.id] ?? false;
    }
    library.removed
      ..clear()
      ..addAll(oldRemoved);
    return false;
  }
}
