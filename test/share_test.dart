import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/book.dart';

void main() {
  test('export one song only, exclude the note and preserve original', () {
    final s = Song('Track', '[Am]Test', 'Private', shift: -2, bpm: 110);
    final raw = shareScore(s);
    final song = unpack(raw).single;
    expect(raw, isNot(contains('Private')));
    expect(song.memo, isEmpty);
    expect(song.body, s.body);
    expect(song.title, s.title);
    expect(song.shift, -2);
    expect(song.bpm, 110);
    expect(s.memo, 'Private');
  });
}
