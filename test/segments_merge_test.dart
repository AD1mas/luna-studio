import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/book.dart';
import 'package:luna_studio/music/merge.dart';

Song segmentSong({
  String chorus = 'Початковий приспів',
  int bpm = 84,
}) => Song(
      'Пісня',
      '',
      '',
      bpm: bpm,
      segments: {
        'version': 1,
        'definitions': {
          'verse': {'name': 'Куплет', 'body': '# Куплет\nРядок'},
          'chorus': {
            'name': 'Приспів',
            'body': '# Приспів\n$chorus',
          },
        },
        'order': [
          {'type': 'segment', 'id': 'verse'},
          {'type': 'segment', 'id': 'chorus'},
          {'type': 'segment', 'id': 'verse'},
          {'type': 'segment', 'id': 'chorus'},
        ],
      },
    );

void main() {
  test('independent metadata and segment edits merge together', () {
    final base = segmentSong();
    final local = segmentSong(chorus: 'Оновлений приспів');
    final incoming = segmentSong(bpm: 102);

    final result = mergeSongs(base, local, incoming);

    expect(result.hasConflicts, isFalse);
    expect(result.merged.bpm, 102);
    expect(result.merged.body, contains('Оновлений приспів'));
    expect('Оновлений приспів'.allMatches(result.merged.body).length, 2);
  });

  test('different edits to shared segment structure are surfaced', () {
    final base = segmentSong();
    final local = segmentSong(chorus: 'Мій приспів');
    final incoming = segmentSong(chorus: 'Їхній приспів');

    final result = mergeSongs(base, local, incoming);

    expect(
      result.conflicts.map((conflict) => conflict.field),
      contains('Структура сегментів'),
    );
    expect(result.merged.body, contains('Мій приспів'));
  });
}
