import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/book.dart';

void main() {
  test('hide only unmodified examples', () {
    final old = examples();
    old.first.memo = 'My edits';
    expect(deviceSongs(null), isEmpty);
    expect(deviceSongs(pack(old)).single.memo, 'My edits');
  });
  test('bulk copy is repeatable and keeps local changes', () {
    final songs = [Song('A', 'local', '')];
    final cloud = [Song('A', 'remote', ''), Song('B', '', 'private')];
    expect(addCopies(songs, cloud), 2);
    expect(addCopies(songs, cloud), 0);
    expect(songs.first.body, 'local');
    expect(songs.last.memo, 'private');
  });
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
