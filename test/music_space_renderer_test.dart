import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/music.dart';
import 'package:luna_studio/music_space/arrangement.dart';
import 'package:luna_studio/music_space/engine.dart';
import 'package:luna_studio/music_space/generator.dart';
import 'package:luna_studio/music_space/renderer.dart';

void main() {
  group('ArrangementPcmRenderer', () {
    test(
      'renders the event generator output as a synchronized WAV preview',
      () {
        final arrangement = GenrePatternGenerator.generate(
          id: 'preview',
          songId: 'song',
          name: 'Preview',
          chords: [Chord.parse('Am')!, Chord.parse('F')!],
          bpm: 120,
          beatsPerBar: 6,
          meterDenominator: 8,
          style: BackingStyle.ballad,
          barsPerChord: 1,
        );

        final rendered = ArrangementPcmRenderer.render(arrangement);

        expect(rendered.duration, const Duration(seconds: 3));
        expect(rendered.eventCount, arrangement.notes.length);
        expect(rendered.wav.length, greaterThan(44));
        expect(rendered.wav.take(4).toList(), [0x52, 0x49, 0x46, 0x46]);
        expect(
          ByteData.sublistView(rendered.wav).getUint32(40, Endian.little),
          rendered.wav.length - 44,
        );
      },
    );

    test('honors mute, solo and per-track volume during rendering', () {
      const arrangement = MusicArrangement(
        id: 'mix',
        songId: 'song',
        name: 'Mix',
        bpm: 120,
        loopEndTick: 960,
        tracks: [
          ArrangementTrack(
            id: 'bass',
            name: 'Bass',
            kind: ArrangementTrackKind.bass,
            solo: true,
            volume: .5,
          ),
          ArrangementTrack(
            id: 'melody',
            name: 'Melody',
            kind: ArrangementTrackKind.melody,
          ),
          ArrangementTrack(
            id: 'muted',
            name: 'Muted',
            kind: ArrangementTrackKind.other,
            muted: true,
          ),
        ],
        notes: [
          ArrangementNote(
            id: 'bass_note',
            trackId: 'bass',
            startTick: 0,
            durationTicks: 480,
            midi: 40,
          ),
          ArrangementNote(
            id: 'melody_note',
            trackId: 'melody',
            startTick: 0,
            durationTicks: 480,
            midi: 72,
          ),
          ArrangementNote(
            id: 'muted_note',
            trackId: 'muted',
            startTick: 0,
            durationTicks: 480,
            midi: 60,
          ),
        ],
      );

      final rendered = ArrangementPcmRenderer.render(arrangement);

      expect(rendered.eventCount, 1);
      expect(rendered.wav.length, greaterThan(44));
    });

    test('rejects invalid master volume', () {
      const arrangement = MusicArrangement(
        id: 'empty',
        songId: 'song',
        name: 'Empty',
        loopEndTick: 960,
      );

      expect(
        () => ArrangementPcmRenderer.render(arrangement, masterVolume: 1.1),
        throwsArgumentError,
      );
    });
  });
}
