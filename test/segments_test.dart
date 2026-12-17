import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/book.dart';

void main() {
  test('legacy songs remain legacy until explicitly converted', () {
    final song = Song('Old', '# Куплет\nРядок\n# Приспів\nПриспів', '');
    final restored = unpack(pack([song])).single;

    expect(restored.usesSegments, isFalse);
    expect(restored.body, song.body);
  });

  test('editing one definition updates every occurrence in rendered song', () {
    final song = Song(
      'Повтори',
      '',
      '',
      segments: {
        'version': 1,
        'definitions': {
          'verse': {'name': 'Куплет', 'body': '# Куплет\nСтарий рядок'},
          'chorus': {'name': 'Приспів', 'body': '# Приспів\nСтарий приспів'},
        },
        'order': [
          {'type': 'segment', 'id': 'verse'},
          {'type': 'segment', 'id': 'chorus'},
          {'type': 'segment', 'id': 'verse'},
          {'type': 'segment', 'id': 'chorus'},
        ],
      },
    );

    final updated = cloneSegments(song.segments!);
    updated['definitions']['chorus']['body'] = '# Приспів\nНовий приспів';
    final changed = Song('Повтори', '', '', segments: updated);

    expect(changed.body, contains('Новий приспів'));
    expect('Новий приспів'.allMatches(changed.body).length, 2);
    expect(validSegmentsData(changed.segments), isTrue);
  });

  test('segment structure survives portable JSON round trip', () {
    final song = Song(
      'Пісня',
      '',
      '',
      segments: {
        'version': 1,
        'definitions': {
          'hook': {'name': 'Хук', 'body': '[Am]Мій рядок'},
        },
        'order': [
          {'type': 'segment', 'id': 'hook'},
          {'type': 'segment', 'id': 'hook'},
        ],
      },
    );

    final restored = unpack(pack([song])).single;

    expect(restored.segments, song.segments);
    expect(restored.body, '[Am]Мій рядок\n\n[Am]Мій рядок');
  });

  test('invalid references and malformed definitions are rejected', () {
    expect(
      validSegmentsData({
        'version': 1,
        'definitions': {
          'verse': {'name': 'Куплет', 'body': 'Текст'},
        },
        'order': [
          {'type': 'segment', 'id': 'missing'},
        ],
      }),
      isFalse,
    );
    expect(
      validSegmentsData({
        'version': 1,
        'definitions': {
          'verse': {'name': '', 'body': 'Текст'},
        },
        'order': [
          {'type': 'segment', 'id': 'verse'},
        ],
      }),
      isFalse,
    );
  });
}
