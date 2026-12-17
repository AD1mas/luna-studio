import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music_space/engine.dart';

void main() {
  group('BackingTrackEngine', () {
    test('parses a progression and renders a synchronized WAV', () {
      final chords = BackingTrackEngine.parseProgression('Am F C G');
      final track = BackingTrackEngine.render(
        chords: chords,
        bpm: 120,
        beatsPerBar: 4,
        style: BackingStyle.acoustic,
        barsPerChord: 1,
      );

      expect(chords, hasLength(4));
      expect(track.duration.inSeconds, 8);
      expect(track.eventCount, greaterThan(0));
      expect(track.wav.length, greaterThan(44));
      expect(track.wav.take(4).toList(), [0x52, 0x49, 0x46, 0x46]);
    });

    test('normalizes a quiet mix close to the target peak', () {
      final track = BackingTrackEngine.render(
        chords: BackingTrackEngine.parseProgression('Am F C G'),
        bpm: 92,
        beatsPerBar: 5,
        style: BackingStyle.ballad,
        barsPerChord: 1,
      );
      final data = ByteData.sublistView(track.wav);
      var peak = 0;
      for (var offset = 44; offset < track.wav.length; offset += 2) {
        final sample = data.getInt16(offset, Endian.little).abs();
        if (sample > peak) peak = sample;
      }
      expect(peak, greaterThan(25000));
      expect(peak, lessThanOrEqualTo(27000));
    });

    test(
      'genre changes the arrangement without changing the meter duration',
      () {
        final chords = BackingTrackEngine.parseProgression('Am F C G');
        final acoustic = BackingTrackEngine.render(
          chords: chords,
          bpm: 100,
          beatsPerBar: 5,
          style: BackingStyle.acoustic,
          barsPerChord: 1,
        );
        final rock = BackingTrackEngine.render(
          chords: chords,
          bpm: 100,
          beatsPerBar: 5,
          style: BackingStyle.rock,
          barsPerChord: 1,
        );
        expect(acoustic.duration, rock.duration);
        expect(acoustic.eventCount, isNot(rock.eventCount));
      },
    );

    test('blues style renders a non-empty synchronized WAV track', () {
      final track = BackingTrackEngine.render(
        chords: BackingTrackEngine.parseProgression('A7 D7 E7 A7'),
        bpm: 92,
        beatsPerBar: 4,
        style: BackingStyle.blues,
      );

      expect(track.wav.length, greaterThan(44));
      expect(track.wav.take(4).toList(), [0x52, 0x49, 0x46, 0x46]);
      expect(track.duration.inMilliseconds, greaterThan(0));
      expect(track.eventCount, greaterThan(0));
    });

    test('rejects an unknown chord instead of silently skipping it', () {
      expect(
        () => BackingTrackEngine.parseProgression('Am H7 C'),
        throwsFormatException,
      );
    });

    test('rejects an empty progression', () {
      expect(
        () => BackingTrackEngine.parseProgression('  , |  '),
        throwsFormatException,
      );
    });
  });
}
