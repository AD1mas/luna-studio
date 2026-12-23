import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/chord_layer.dart';

void main() {
  test('separates valid inline chords from lyrics and preserves invalid tags', () {
    final document = ChordLayerDocument.fromInline(
      '# Куплет\n[Am]Тихо [F]плине [not-a-chord]ніч',
    );

    expect(document.lyrics, '# Куплет\nТихо плине [not-a-chord]ніч');
    expect(document.anchors.map((a) => (a.offset, a.chord)), [
      (9, 'Am'),
      (14, 'F'),
    ]);
    expect(
      document.toInline(),
      '# Куплет\n[Am]Тихо [F]плине [not-a-chord]ніч',
    );
  });

  test('round-trips repeated and adjacent chord anchors', () {
    final document = ChordLayerDocument.fromInline('[Am][F]слово [G]');
    expect(document.lyrics, 'слово ');
    expect(document.anchors.map((a) => (a.offset, a.chord)), [
      (0, 'Am'),
      (0, 'F'),
      (6, 'G'),
    ]);
    expect(document.toInline(), '[Am][F]слово [G]');
  });

  test('inserting text before a chord keeps it attached to original lyrics', () {
    final document = ChordLayerDocument.fromInline('слово [Am]далі');
    final before = document.lyrics;
    document.applyTextEdit(before, 'нове слово далі');

    expect(document.lyrics, 'нове слово далі');
    expect(document.anchors.single.offset, 'нове слово '.length);
    expect(document.toInline(), 'нове слово [Am]далі');
  });

  test('anchors inside replaced text are removed and later anchors shift', () {
    final document = ChordLayerDocument.fromInline('[Am]перший [F]другий [G]третій');
    final before = document.lyrics;
    document.applyTextEdit(before, 'новий третій');

    expect(document.anchors.map((a) => a.chord), ['G']);
    expect(document.toInline(), 'новий [G]третій');
  });

  test('selected text replacement preserves anchors outside the selection', () {
    final document = ChordLayerDocument.fromInline('one [Am]one [F]last');
    final before = document.lyrics;

    document.applyTextEdit(
      before,
      'x one last',
      replacedStart: 0,
      replacedEnd: 3,
      insertedLength: 1,
    );

    expect(document.anchors.map((a) => a.offset), [2, 6]);
    expect(document.toInline(), 'x [Am]one [F]last');
  });

  test('undo snapshot can restore anchors removed by a text edit', () {
    final document = ChordLayerDocument.fromInline('слово [Am]далі');
    final originalLyrics = document.lyrics;
    final originalAnchors = document.copyAnchors();

    document.applyTextEdit(originalLyrics, 'інший текст');
    expect(document.anchors, isEmpty);

    document.applyTextEdit(document.lyrics, originalLyrics);
    document.restoreAnchors(originalAnchors);
    expect(document.toInline(), 'слово [Am]далі');
  });

  test('chords can be edited, moved and removed without changing lyrics', () {
    final document = ChordLayerDocument.fromInline('слово далі');
    document.add(0, 'Am');
    final anchor = document.anchors.single;
    document.update(anchor, 'F');
    document.move(document.anchors.single, 6);

    expect(document.toInline(), 'слово [F]далі');
    document.remove(document.anchors.single);
    expect(document.toInline(), 'слово далі');
  });
}
