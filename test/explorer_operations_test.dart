import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/book.dart';
import 'package:luna_studio/explorer/operations.dart';
import 'package:luna_studio/library/models.dart';

void main() {
  group('ExplorerOperations', () {
    test('moves a folder tree without changing track assignments', () async {
      final library = Library();
      final source = library.createFolder('Source');
      final child = library.createFolder('Child', parentId: source.id);
      final destination = library.createFolder('Destination');
      final track = Track(Song('Song', '[C]Text', ''), folder: child.id);
      library.tracks.add(track);
      final operations = ExplorerOperations(
        library: library,
        persist: () async => true,
        onMoveTrack: (track, toTrash) async => true,
      );

      final result = await operations.moveFolder(
        source,
        targetFolder: destination.id,
        keepInBin: {},
      );

      expect(result.ok, isTrue);
      expect(source.parentId, destination.id);
      expect(track.folder, child.id);
      expect(library.folderPath(child.id), 'Destination / Source / Child');
    });

    test('rejects moving a folder into its descendant', () async {
      final library = Library();
      final source = library.createFolder('Source');
      final child = library.createFolder('Child', parentId: source.id);
      final operations = ExplorerOperations(
        library: library,
        persist: () async => true,
        onMoveTrack: (track, toTrash) async => true,
      );

      final result = await operations.moveFolder(
        source,
        targetFolder: child.id,
        keepInBin: {},
      );

      expect(result.failure, ExplorerOperationFailure.invalidFolderMove);
      expect(source.parentId, isNull);
      expect(child.parentId, source.id);
    });

    test('detects exact content duplicates, not title-only matches', () {
      final library = Library();
      final folder = library.createFolder('Archive')..trash = true;
      final active = Track(Song('Same title', '[C]Original', ''));
      final exactCopy = Track(
        Song('Same title', '[C]Original', ''),
        folder: folder.id,
      );
      final titleOnlyMatch = Track(
        Song('Same title', '[G]Different body', ''),
        folder: folder.id,
      );
      library.tracks.addAll([active, exactCopy, titleOnlyMatch]);
      final operations = ExplorerOperations(
        library: library,
        persist: () async => true,
        onMoveTrack: (track, toTrash) async => true,
      );

      final duplicates = operations.findFolderDuplicates(folder);

      expect(duplicates, contains(same(exactCopy)));
      expect(duplicates, isNot(contains(same(titleOnlyMatch))));
    });

    test('rolls a folder move back when persistence fails', () async {
      final library = Library();
      final source = library.createFolder('Source');
      final destination = library.createFolder('Destination');
      final track = Track(Song('Song', 'Text', ''), folder: source.id);
      library.tracks.add(track);
      final oldOrder = source.order;
      final operations = ExplorerOperations(
        library: library,
        persist: () async => false,
        onMoveTrack: (track, toTrash) async => true,
      );

      final result = await operations.moveFolder(
        source,
        targetFolder: destination.id,
        keepInBin: {},
      );

      expect(result.failure, ExplorerOperationFailure.saveFailed);
      expect(source.parentId, isNull);
      expect(source.order, oldOrder);
      expect(track.folder, source.id);
      expect(track.trash, isFalse);
    });

    test(
      'restores a folder tree while keeping selected duplicates in trash',
      () async {
        final library = Library();
        final parent = library.createFolder('Deleted parent')..trash = true;
        final folder = library.createFolder('Folder', parentId: parent.id)
          ..trash = true;
        final child = library.createFolder('Child', parentId: folder.id)
          ..trash = true;
        final duplicate = Track(
          Song('Duplicate', '[C]Text', ''),
          folder: child.id,
        );
        library.tracks.add(duplicate);
        final operations = ExplorerOperations(
          library: library,
          persist: () async => true,
          onMoveTrack: (track, toTrash) async => true,
        );

        final saved = await operations.restoreFolder(
          folder,
          keepInBin: {duplicate.id},
        );

        expect(saved, isTrue);
        expect(folder.parentId, isNull);
        expect(folder.trash, isFalse);
        expect(child.trash, isFalse);
        expect(duplicate.trash, isTrue);
      },
    );

    test(
      'rolls back permanent folder deletion when persistence fails',
      () async {
        final library = Library();
        final folder = library.createFolder('Folder')..trash = true;
        final child = library.createFolder('Child', parentId: folder.id)
          ..trash = true;
        final track = Track(Song('Song', 'Text', ''), folder: child.id, rev: 4);
        library.tracks.add(track);
        final operations = ExplorerOperations(
          library: library,
          persist: () async => false,
          onMoveTrack: (track, toTrash) async => true,
        );

        final saved = await operations.purgeFolder(folder);

        expect(saved, isFalse);
        expect(library.folderById(folder.id), same(folder));
        expect(library.folderById(child.id), same(child));
        expect(library.tracks, contains(same(track)));
        expect(track.trash, isFalse);
        expect(library.removed, isEmpty);
      },
    );

    test('restores a track after a failed trash callback', () async {
      final library = Library();
      final track = Track(Song('Song', 'Text', ''), folder: 'source');
      library.tracks.add(track);
      final operations = ExplorerOperations(
        library: library,
        persist: () async => true,
        onMoveTrack: (item, toTrash) async {
          item.trash = toTrash;
          return false;
        },
      );

      final result = await operations.moveTrack(
        track,
        targetFolder: null,
        toTrash: true,
      );

      expect(result.failure, ExplorerOperationFailure.saveFailed);
      expect(track.folder, 'source');
      expect(track.trash, isFalse);
    });

    test(
      'clears trashed folders and tracks as one persisted operation',
      () async {
        final library = Library();
        final folder = library.createFolder('Folder')..trash = true;
        final child = library.createFolder('Child', parentId: folder.id);
        final nestedTrack = Track(
          Song('Nested', 'Text', ''),
          folder: child.id,
          rev: 2,
        );
        final looseTrack = Track(
          Song('Loose', 'Text', ''),
          rev: 3,
          trash: true,
        );
        library.tracks.addAll([nestedTrack, looseTrack]);
        final operations = ExplorerOperations(
          library: library,
          persist: () async => true,
          onMoveTrack: (track, toTrash) async => true,
        );

        expect(operations.hasTrash, isTrue);
        final saved = await operations.clearTrash();

        expect(saved, isTrue);
        expect(library.folders, isEmpty);
        expect(library.tracks, isEmpty);
        expect(library.removed, {
          '${nestedTrack.id}': 2,
          '${looseTrack.id}': 3,
        });
        expect(operations.hasTrash, isFalse);
      },
    );
  });
}
