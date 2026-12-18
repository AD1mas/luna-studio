import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music_space/arrangement.dart';
import 'package:luna_studio/music/music.dart';

void main() {
  group('MusicArrangement', () {
    test('new arrangements use the 120 BPM starter tempo', () {
      const arrangement = MusicArrangement(
        id: 'new',
        songId: 'song',
        name: 'New backing',
      );
      expect(arrangement.bpm, 120);
    });

    test('round-trips independent arrangement data', () {
      const arrangement = MusicArrangement(
        id: 'arr_1',
        songId: 'song_1',
        name: 'Акустична версія',
        bpm: 96,
        meterNumerator: 6,
        meterDenominator: 8,
        loopEndTick: 5760,
        keyRoot: 9,
        keyMode: MusicalMode.minor,
        tracks: [
          ArrangementTrack(
            id: 'melody',
            name: 'Мелодія',
            kind: ArrangementTrackKind.melody,
            solo: true,
          ),
        ],
        notes: [
          ArrangementNote(
            id: 'note_1',
            trackId: 'melody',
            startTick: 0,
            durationTicks: 480,
            midi: 69,
          ),
        ],
      );

      final restored = MusicArrangement.fromJson(arrangement.toJson());
      expect(restored.songId, 'song_1');
      expect(restored.meterNumerator, 6);
      expect(restored.meterDenominator, 8);
      expect(restored.ticksPerBar, 2880);
      expect(restored.notes.single.midi, 69);
      expect(restored.keyMode, MusicalMode.minor);
      expect(restored.tracks.single.solo, isTrue);
      expect(restored.isValid, isTrue);
    });

    test('exports a portable editable event sequence, not audio bytes', () {
      const arrangement = MusicArrangement(
        id: 'sequence',
        songId: 'preview',
        name: 'Am progression',
        bpm: 108,
        loopEndTick: 1920,
        tracks: [
          ArrangementTrack(
            id: 'bass',
            name: 'Бас',
            kind: ArrangementTrackKind.bass,
          ),
          ArrangementTrack(
            id: 'drums',
            name: 'Ударні',
            kind: ArrangementTrackKind.percussion,
          ),
        ],
        notes: [
          ArrangementNote(
            id: 'bass_1',
            trackId: 'bass',
            startTick: 0,
            durationTicks: 960,
            midi: 45,
            velocity: .8,
          ),
          ArrangementNote(
            id: 'kick_1',
            trackId: 'drums',
            startTick: 0,
            durationTicks: 160,
            midi: 36,
            velocity: .9,
          ),
          ArrangementNote(
            id: 'hat_1',
            trackId: 'drums',
            startTick: 480,
            durationTicks: 60,
            midi: 42,
            velocity: .35,
          ),
        ],
      );

      final encoded = ArrangementSequenceCodec.encode(arrangement);
      final restored = ArrangementSequenceCodec.decode(encoded);

      expect(encoded, contains('"format": "luma.music-arrangement"'));
      expect(encoded, contains('"notes"'));
      expect(encoded, isNot(contains('"wav"')));
      expect(restored.notes, hasLength(3));
      expect(restored.notes.map((note) => note.trackId).toSet(), {
        'bass',
        'drums',
      });
      expect(restored.notes.map((note) => note.startTick).toSet(), {0, 480});
      expect(restored.isValid, isTrue);
    });

    test('applies mute and solo rules to independent tracks', () {
      const arrangement = MusicArrangement(
        id: 'mix',
        songId: 'song',
        name: 'Mixer',
        tracks: [
          ArrangementTrack(
            id: 'bass',
            name: 'Bass',
            kind: ArrangementTrackKind.bass,
            solo: true,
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
            solo: true,
          ),
        ],
      );

      expect(arrangement.hasSoloTracks, isTrue);
      expect(arrangement.isTrackAudible('bass'), isTrue);
      expect(arrangement.isTrackAudible('melody'), isFalse);
      expect(arrangement.isTrackAudible('muted'), isFalse);
      expect(arrangement.isTrackAudible('missing'), isFalse);
    });

    test('supports arbitrary beat subdivisions using integer ticks', () {
      const arrangement = MusicArrangement(
        id: 'arr',
        songId: 'song',
        name: 'Test',
      );

      expect(arrangement.ticksForSubdivision(2), 480);
      expect(arrangement.ticksForSubdivision(3), 320);
      expect(arrangement.ticksForSubdivision(4), 240);
      expect(arrangement.quantizeTick(350, subdivisionsPerQuarter: 3), 320);
    });

    test('rejects notes that reference missing tracks or exceed the loop', () {
      const missingTrack = MusicArrangement(
        id: 'arr',
        songId: 'song',
        name: 'Test',
        tracks: [],
        notes: [
          ArrangementNote(
            id: 'n',
            trackId: 'unknown',
            startTick: 0,
            durationTicks: 120,
            midi: 60,
          ),
        ],
      );
      const outsideLoop = MusicArrangement(
        id: 'arr',
        songId: 'song',
        name: 'Test',
        tracks: [
          ArrangementTrack(
            id: 'melody',
            name: 'Мелодія',
            kind: ArrangementTrackKind.melody,
          ),
        ],
        notes: [
          ArrangementNote(
            id: 'n',
            trackId: 'melody',
            startTick: 7600,
            durationTicks: 200,
            midi: 60,
          ),
        ],
      );

      expect(missingTrack.isValid, isFalse);
      expect(outsideLoop.isValid, isFalse);
      expect(
        () => MusicArrangement.fromJson(outsideLoop.toJson()),
        throwsFormatException,
      );
    });
  });

  group('MusicalKeyDetector', () {
    test('returns ranked key candidates for a C major collection', () {
      final candidates = MusicalKeyDetector.detect([
        60,
        64,
        67,
        72,
        76,
        79,
        84,
        88,
        91,
      ]);

      expect(candidates, isNotEmpty);
      expect(candidates.first.root, 0);
      expect(candidates.first.mode, MusicalMode.major);
      expect(candidates, hasLength(3));
    });

    test('returns no suggestion for an empty note collection', () {
      expect(MusicalKeyDetector.detect([]), isEmpty);
    });

    test('estimates likely keys from a chord progression', () {
      final candidates = MusicalKeyDetector.detectChords([
        Chord.parse('Am')!,
        Chord.parse('F')!,
        Chord.parse('C')!,
        Chord.parse('G')!,
      ]);

      expect(candidates, hasLength(3));
      expect(candidates.first.root, inInclusiveRange(0, 11));
      expect(candidates.first.score, greaterThan(candidates.last.score));
      expect(MusicalKeyDetector.detectChords([]), isEmpty);
    });
  });
}
