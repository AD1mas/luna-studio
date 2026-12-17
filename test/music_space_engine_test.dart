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
