import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/music.dart';
import 'package:luna_studio/music/book.dart';

void main() {
  test('new songs do not assume an author tempo', () {
    final song = Song('Нова пісня', '', '');
    expect(song.bpm, isNull);
    expect(song.toJson()['bpm'], isNull);
  });

  test('strumming distinguishes muted hits from rests', () {
    expect(validRhythm('strum', ['down', 'mute', 'rest', 'up']), isTrue);
    expect(validRhythm('strum', ['down', 'silence']), isFalse);
  });

  test('Generated shapes contain exactly chord tones', () {
    for (final root in notes) {
      for (final suffix in intervals.keys) {
        final c = Chord.parse(root + suffix)!;
        final f = c.shape;
        expect(
          {
            for (int j = 0; j < 6; j++)
              if (f[j] >= 0) (tuning[j] + f[j]) % 12,
          },
          equals(c.tones.toSet()),
          reason: c.label,
        );
      }
    }
  });
  test('shift and flats', () {
    expect(Chord.parse('Bb', -1)!.label, 'A');
    expect(Chord.parse('Bm', 2)!.label, 'C#m');
    expect(Chord.parse('Em', -12)!.label, 'Em');
  });
  test('restore original lyrics and settings', () {
    final demo = examples();
    demo.first.shift = 2;
    final restored = unpack(pack(demo));
    expect(restored.first.chords.first.label, 'F#m');
    expect(restored.first.body, demo.first.body);
    expect(pack(restored), pack(demo));
    expect(() => unpack('{}'), throwsFormatException);
  });
  test('counts unique chords and preserves rhythm metadata', () {
    final song = Song(
      'Ритм',
      '# Куплет\n[Am]Один [F]ряд\n# Приспів\n[Am]Знову [F]тут',
      'Приватна нотатка',
      bpm: 92,
      meterNumerator: 6,
      meterDenominator: 8,
      rhythmType: 'strum',
      rhythmPattern: ['down', 'rest', 'down', 'down'],
      sectionRhythms: {
        'Приспів': {
          'type': 'picking',
          'pattern': ['5', '3', '2', '1', '2', '3'],
        },
      },
    );

    expect(song.uniqueChordCount, 2);
    expect(song.sectionNames, ['Куплет', 'Приспів']);

    final restored = unpack(pack([song])).single;
    expect(restored.uniqueChordCount, 2);
    expect(restored.meterNumerator, 6);
    expect(restored.meterDenominator, 8);
    expect(restored.rhythmPattern, ['down', 'rest', 'down', 'down']);
    expect(restored.sectionRhythms['Приспів']['pattern'], [
      '5',
      '3',
      '2',
      '1',
      '2',
      '3',
    ]);

    final portable = unpack(shareScore(song)).single;
    expect(portable.memo, isEmpty);
    expect(portable.rhythmType, 'strum');
    expect(portable.sectionRhythms, restored.sectionRhythms);
  });

  test('song genre is preserved in library JSON and shared scores', () {
    final song = Song(
      'Рок-композиція',
      '[Am]Текст',
      '',
      genre: 'rock',
      keyRoot: 9,
      keyMode: MusicalMode.minor,
    );

    final restored = unpack(pack([song])).single;
    expect(restored.genre, 'rock');
    expect(songGenreLabel(restored.genre), 'Рок');

    final shared = unpack(shareScore(song)).single;
    expect(shared.genre, 'rock');
    expect(shared.keyRoot, 9);
    expect(shared.keyMode, MusicalMode.minor);
  });

  test('song key is optional, serialized, and preserved in shared scores', () {
    final unkeyed = Song('Без тональності', '[Am]Текст', '');
    expect(unkeyed.keyRoot, isNull);
    expect(unkeyed.keyMode, isNull);

    final keyed = Song(
      'Ля мінор',
      '[Am]Текст',
      '',
      keyRoot: 9,
      keyMode: MusicalMode.minor,
    );
    final restored = unpack(pack([keyed])).single;
    expect(restored.keyRoot, 9);
    expect(restored.keyMode, MusicalMode.minor);

    final shared = unpack(shareScore(keyed)).single;
    expect(shared.keyRoot, 9);
    expect(shared.keyMode, MusicalMode.minor);
  });

  test('rejects incomplete or out-of-range song key metadata', () {
    expect(
      () => unpack(
        '{"version":1,"songs":[{"title":"X","body":"","memo":"","keyRoot":12,"keyMode":"major"}]}',
      ),
      throwsFormatException,
    );
    expect(
      () => unpack(
        '{"version":1,"songs":[{"title":"X","body":"","memo":"","keyRoot":0}]}',
      ),
      throwsFormatException,
    );
  });

  test(
    'scale definitions distinguish key, scale, and melodic-minor direction',
    () {
      expect(ScaleDefinition.pitchClasses(9, MusicalScale.harmonicMinor), [
        9,
        11,
        0,
        2,
        4,
        5,
        8,
      ]);
      expect(ScaleDefinition.pitchClasses(9, MusicalScale.melodicMinor), [
        9,
        11,
        0,
        2,
        4,
        6,
        8,
      ]);
      expect(
        ScaleDefinition.pitchClasses(
          9,
          MusicalScale.melodicMinor,
          descending: true,
        ),
        [9, 11, 0, 2, 4, 5, 7],
      );
      expect(ScaleDefinition.pitchClasses(0, MusicalScale.blues), [
        0,
        3,
        5,
        6,
        7,
        10,
      ]);
    },
  );

  test('legacy numeric BPM survives and a missing BPM remains unknown', () {
    final withTempo = unpack(
      '{"version":1,"songs":[{"title":"Стара","body":"[Am]Текст","memo":"","bpm":84}]}',
    ).single;
    final withoutTempo = unpack(
      '{"version":1,"songs":[{"title":"Чернетка","body":"Текст","memo":""}]}',
    ).single;

    expect(withTempo.bpm, 84);
    expect(withoutTempo.bpm, isNull);
    expect(unpack(pack([withoutTempo])).single.bpm, isNull);
  });

  test('legacy songs default to a 4/4 meter without a forced rhythm', () {
    final restored = unpack(
      '{"version":1,"songs":[{"title":"Стара","body":"[Am]Текст","memo":"","shift":0,"bpm":84}]}',
    ).single;
    expect(restored.meterNumerator, 4);
    expect(restored.meterDenominator, 4);
    expect(restored.rhythmPattern, isEmpty);
    expect(restored.uniqueChordCount, 1);
  });
  test('shared strum WAV contains audible pitched PCM for all registers', () {
    for (final midi in [36, 60, 84]) {
      final sample = strum([midi]);
      final data = ByteData.sublistView(sample);
      expect(sample.length, 44 + 22050 * 2 * 2);
      expect(sample.take(4).toList(), [0x52, 0x49, 0x46, 0x46]);
      expect(data.getUint32(24, Endian.little), 22050);
      var peak = 0;
      for (var offset = 44; offset < sample.length; offset += 2) {
        final value = data.getInt16(offset, Endian.little).abs();
        if (value > peak) peak = value;
      }
      expect(peak, greaterThan(1000), reason: 'MIDI $midi');
    }
    expect(strum([60, 64, 67]).length, 44 + 22050 * 2 * 2);
  });

  test('metronome click is a short valid WAV sample', () {
    final sample = clickSample(84);
    expect(sample.length, 44 + 2 * (22050 ~/ 12));
    expect(sample[0], 0x52);
    expect(sample[1], 0x49);
    expect(sample[2], 0x46);
    expect(sample[3], 0x46);
  });
}
