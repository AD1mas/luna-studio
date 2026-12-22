import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/book.dart';
import 'package:luna_studio/music/music.dart';
import 'package:luna_studio/music/merge.dart';

Song song(String body, {String title = 'Пісня', int bpm = 84}) =>
    Song(title, body, '', bpm: bpm);

void main() {
  test('three-way merge combines independent lyric edits', () {
    final base = song('Перший рядок\nДругий рядок\nТретій рядок');
    final local = song('Перший рядок локально\nДругий рядок\nТретій рядок');
    final incoming = song('Перший рядок\nДругий рядок\nТретій рядок зовні');

    final result = mergeSongs(base, local, incoming);

    expect(result.hasConflicts, isFalse);
    expect(
      result.merged.body,
      'Перший рядок локально\nДругий рядок\nТретій рядок зовні',
    );
  });

  test('three-way merge reports overlapping lyric edits and keeps local', () {
    final base = song('Початок\nСпільний рядок\nКінець');
    final local = song('Початок\nМій рядок\nКінець');
    final incoming = song('Початок\nЇхній рядок\nКінець');

    final result = mergeSongs(base, local, incoming);

    expect(result.hasConflicts, isTrue);
    expect(
      result.conflicts.any((conflict) => conflict.field == 'Текст'),
      isTrue,
    );
    expect(result.merged.body, local.body);
  });

  test('insertion at the start of another edit is preserved', () {
    final base = song('A\nB\nC');
    final local = song('A\nНова вставка\nB\nC');
    final incoming = song('A\nB змінений\nC');

    final result = mergeSongs(base, local, incoming);

    expect(result.hasConflicts, isFalse);
    expect(result.merged.body, 'A\nНова вставка\nB змінений\nC');
  });

  test('metadata changed on one side is accepted automatically', () {
    final base = song('Текст');
    final local = song('Текст', bpm: 100);
    final incoming = song('Новий текст');

    final result = mergeSongs(base, local, incoming);

    expect(result.merged.bpm, 100);
    expect(result.merged.body, 'Новий текст');
    expect(result.hasConflicts, isFalse);
  });

  test('song key metadata is preserved and merged independently', () {
    final base = song('Текст');
    final local = Song(
      'Пісня',
      'Текст',
      '',
      keyRoot: 9,
      keyMode: MusicalMode.minor,
    );
    final incoming = song('Новий текст');

    final result = mergeSongs(base, local, incoming);

    expect(result.merged.keyRoot, 9);
    expect(result.merged.keyMode, MusicalMode.minor);
    expect(result.hasConflicts, isFalse);
  });

  test('clearing an optional BPM merges independently from lyric edits', () {
    final base = song('Текст', bpm: 84);
    final local = Song('Пісня', 'Текст', '', bpm: null);
    final incoming = song('Новий текст', bpm: 84);

    final result = mergeSongs(base, local, incoming);

    expect(result.merged.bpm, isNull);
    expect(result.merged.body, 'Новий текст');
    expect(result.hasConflicts, isFalse);
  });

  test('same metadata field changed differently becomes a conflict', () {
    final base = song('Текст', bpm: 84);
    final local = song('Текст', bpm: 96);
    final incoming = song('Текст', bpm: 110);

    final result = mergeSongs(base, local, incoming);

    expect(result.merged.bpm, 96);
    expect(result.conflicts.map((c) => c.field), contains('Темп'));
  });
}
