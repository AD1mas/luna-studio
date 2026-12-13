import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/book.dart';
import 'package:luna_studio/library.dart';

void main() {
  test('folder assignments and folder names survive library serialization', () {
    final library = Library();
    library.folders.addAll(['Репертуар', 'Чернетки']);
    final track = Track(
      Song('Пісня', '[Am]Текст', ''),
      folder: 'Репертуар',
    );
    library.tracks.add(track);

    final restored = Library.from(
      jsonDecode(jsonEncode(library.toJson())) as Map<String, dynamic>,
    );

    expect(restored.folders, ['Репертуар', 'Чернетки']);
    expect(restored.tracks.single.folder, 'Репертуар');
    expect(restored.tracks.single.song.title, 'Пісня');
  });

  test('older track records without a folder remain in the root library', () {
    final legacy = Track(Song('Стара пісня', '', '')).toJson()
      ..remove('folder');

    final restored = Track.from(legacy);

    expect(restored.folder, isEmpty);
    expect(restored.song.title, 'Стара пісня');
  });

  test('guest folders and song assignments survive account login', () {
    final vault = Vault();
    final guest = vault.accounts.putIfAbsent('', Library.new);
    guest.folders.add('Репертуар');
    guest.tracks.add(
      Track(Song('Моя пісня', '', ''), folder: 'Репертуар'),
    );

    final account = vault.accounts.putIfAbsent('account', Library.new);
    account.tracks.add(Track(Song('Моя пісня', '', '')));

    vault.login('account', 'Мій профіль');

    expect(account.folders, ['Репертуар']);
    expect(account.tracks.single.folder, 'Репертуар');
  });
}
