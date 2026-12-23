import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/book.dart';
import 'package:luna_studio/library/models.dart';
import 'package:luna_studio/library/vault.dart';

void main() {
  test(
    'last-opened timestamp survives storage and old records default safely',
    () {
      final track = Track(
        Song('Нещодавно відкрита', '', ''),
        lastOpened: 1730000000000,
      );
      final encoded =
          jsonDecode(jsonEncode(track.toJson())) as Map<String, dynamic>;
      expect(Track.from(encoded).lastOpened, 1730000000000);

      encoded.remove('lastOpened');
      expect(Track.from(encoded).lastOpened, 0);
    },
  );

  test('nested folders and assignments survive serialization', () {
    final library = Library();
    final collection = library.createFolder('Мої пісні');
    final album = library.createFolder('Альбоми', parentId: collection.id);
    library.createFolder('2026', parentId: album.id);
    library.tracks.add(Track(Song('Пісня', '[Am]Текст', ''), folder: album.id));

    final restored = Library.from(
      jsonDecode(jsonEncode(library.toJson())) as Map<String, dynamic>,
    );

    expect(restored.folders.map((folder) => folder.name), [
      'Мої пісні',
      'Альбоми',
      '2026',
    ]);
    expect(restored.folderById(album.id)?.parentId, collection.id);
    expect(restored.tracks.single.folder, album.id);
    expect(restored.folderPath(album.id), 'Мої пісні / Альбоми');
  });

  test('legacy folder names migrate to stable folder IDs', () {
    final legacyTrack =
        jsonDecode(
              jsonEncode(
                Track(
                  Song('Стара пісня', '', ''),
                  folder: 'Репертуар',
                ).toJson(),
              ),
            )
            as Map<String, dynamic>;
    final restored = Library.from({
      'folders': ['Репертуар'],
      'tracks': [legacyTrack],
      'removed': <String, int>{},
      'muted': false,
      'drafts': <String, dynamic>{},
      'notes': <String, dynamic>{},
    });

    expect(restored.folders.single.name, 'Репертуар');
    expect(restored.tracks.single.folder, restored.folders.single.id);
  });

  test('older track records without a folder remain in the root library', () {
    final legacy =
        jsonDecode(jsonEncode(Track(Song('Стара пісня', '', '')).toJson()))
              as Map<String, dynamic>
          ..remove('folder');

    final restored = Track.from(legacy);

    expect(restored.folder, isEmpty);
    expect(restored.song.title, 'Стара пісня');
  });

  test('folder recycle-bin state is local and hides contained tracks', () {
    final library = Library();
    final parent = library.createFolder('Видалена папка');
    final child = library.createFolder('Вкладена', parentId: parent.id);
    library.tracks.add(Track(Song('Композиція', '', ''), folder: child.id));
    parent.trash = true;

    expect(library.active, isEmpty);
    expect(library.trashTracks.map((track) => track.song.title), [
      'Композиція',
    ]);
    expect(
      (library.folderSnapshot()['folders'] as List).every(
        (raw) => !(raw as Map).containsKey('trash'),
      ),
      isTrue,
    );

    final restored = Library.from(
      jsonDecode(jsonEncode(library.toJson())) as Map<String, dynamic>,
    );
    expect(restored.folderById(parent.id)?.trash, isTrue);
    expect(restored.active, isEmpty);
  });

  test('cloud folder snapshots preserve local recycle-bin state', () {
    final library = Library();
    final folder = library.createFolder('Локальний кошик');
    folder.trash = true;
    library.applyFolderSnapshot(library.folderSnapshot());
    expect(library.folderById(folder.id)?.trash, isTrue);
  });

  test('folder moves reject cycles', () {
    final library = Library();
    final parent = library.createFolder('Батьківська');
    final child = library.createFolder('Дочірня', parentId: parent.id);

    expect(() => library.moveFolder(parent.id, child.id), throwsStateError);
    expect(library.folderById(child.id)?.parentId, parent.id);
  });

  test('folder moves reject duplicate sibling names', () {
    final library = Library();
    final destination = library.createFolder('Альбоми');
    library.createFolder('2026', parentId: destination.id);
    final source = library.createFolder('2026');

    expect(library.canMoveFolder(source.id, destination.id), isFalse);
    expect(
      () => library.moveFolder(source.id, destination.id),
      throwsStateError,
    );
  });

  test('guest folder hierarchy and song assignments survive login', () {
    final vault = Vault();
    final guest = vault.accounts.putIfAbsent('', Library.new);
    final parent = guest.createFolder('Репертуар');
    final child = guest.createFolder('Альбом', parentId: parent.id);
    guest.tracks.add(Track(Song('Моя пісня', '', ''), folder: child.id));

    final account = vault.accounts.putIfAbsent('account', Library.new);
    account.tracks.add(Track(Song('Моя пісня', '', '')));

    vault.login('account', 'Мій профіль');

    expect(account.folders.map((folder) => folder.name), [
      'Репертуар',
      'Альбом',
    ]);
    expect(account.folders.last.parentId, account.folders.first.id);
    expect(account.tracks.single.folder, account.folders.last.id);
  });
  test('unknown BPM survives local library and history serialization', () {
    final library = Library();
    final track = Track(Song('Без темпу', '[Am]Текст', ''));
    track.history.add(Song('Стара версія', 'Текст', '', bpm: 92));
    library.tracks.add(track);
    library.drafts['draft'] = Song('Чернетка', 'Текст', '');

    final restored = Library.from(
      jsonDecode(jsonEncode(library.toJson())) as Map<String, dynamic>,
    );
    expect(restored.tracks.single.song.bpm, isNull);
    expect(restored.tracks.single.history.single.bpm, 92);
    expect(restored.drafts['draft']!.bpm, isNull);
  });

  test('rhythm metadata survives local library serialization', () {
    final library = Library();
    library.tracks.add(
      Track(
        Song(
          'Ритм',
          '# Куплет\n[Am]Текст',
          '',
          bpm: 96,
          meterNumerator: 6,
          meterDenominator: 8,
          rhythmPattern: ['down', 'rest', 'down', 'down'],
          sectionRhythms: {
            'Куплет': {
              'type': 'picking',
              'pattern': ['5', '3', '2', '1'],
            },
          },
        ),
      ),
    );

    final restored = Library.from(
      jsonDecode(jsonEncode(library.toJson())) as Map<String, dynamic>,
    );
    final song = restored.tracks.single.song;
    expect(song.meterNumerator, 6);
    expect(song.meterDenominator, 8);
    expect(song.rhythmPattern, ['down', 'rest', 'down', 'down']);
    expect(song.sectionRhythms['Куплет']['pattern'], ['5', '3', '2', '1']);
  });
}
