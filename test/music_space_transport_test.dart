import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music_space/arrangement.dart';
import 'package:luna_studio/music_space/transport.dart';

MusicArrangement fixture() => const MusicArrangement(
  id: 'arrangement',
  songId: 'song',
  name: 'Loop test',
  bpm: 120,
  loopEndTick: 1920,
  tracks: [
    ArrangementTrack(
      id: 'melody',
      name: 'Melody',
      kind: ArrangementTrackKind.melody,
    ),
  ],
  notes: [
    ArrangementNote(
      id: 'n0',
      trackId: 'melody',
      startTick: 0,
      durationTicks: 240,
      midi: 60,
    ),
    ArrangementNote(
      id: 'n1',
      trackId: 'melody',
      startTick: 480,
      durationTicks: 240,
      midi: 62,
    ),
    ArrangementNote(
      id: 'n2',
      trackId: 'melody',
      startTick: 960,
      durationTicks: 240,
      midi: 64,
    ),
    ArrangementNote(
      id: 'n3',
      trackId: 'melody',
      startTick: 1440,
      durationTicks: 240,
      midi: 65,
    ),
  ],
);

void main() {
  group('MusicalClock', () {
    test('converts elapsed time to integer musical ticks', () {
      expect(
        MusicalClock.tickAt(
          elapsed: const Duration(milliseconds: 250),
          bpm: 120,
        ),
        480,
      );
      expect(
        MusicalClock.tickAt(
          elapsed: const Duration(milliseconds: 500),
          bpm: 120,
        ),
        960,
      );
    });

    test('converts musical ticks back to elapsed time', () {
      expect(
        MusicalClock.durationForTicks(ticks: 960, bpm: 120),
        const Duration(milliseconds: 500),
      );
    });

    test('rejects invalid clock settings', () {
      expect(
        () => MusicalClock.tickAt(elapsed: Duration.zero, bpm: 0),
        throwsArgumentError,
      );
      expect(
        () => MusicalClock.durationForTicks(
          ticks: 960,
          bpm: 120,
          ticksPerQuarter: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('ArrangementTransport', () {
    test('dispatches events in half-open windows without duplicates', () {
      final transport = ArrangementTransport(fixture(), looping: false);
      transport.start();

      final first = transport.advanceByTicks(480);
      final second = transport.advanceByTicks(480);

      expect(first.map((event) => event.note.id), ['n0']);
      expect(second.map((event) => event.note.id), ['n1']);
      expect(second.single.absoluteTick, 480);
    });

    test(
      'wraps the shared timeline and preserves absolute event positions',
      () {
        final transport = ArrangementTransport(fixture());
        transport.seek(1440);
        transport.start();

        final events = transport.advanceByTicks(960);

        expect(events.map((event) => event.note.id), ['n3', 'n0']);
        expect(events.map((event) => event.absoluteTick), [1440, 1920]);
        expect(transport.localTick, 480);
        expect(transport.absoluteTick, 2400);
      },
    );

    test('stops at loop end when looping is disabled', () {
      final transport = ArrangementTransport(fixture(), looping: false);
      transport.seek(1440);
      transport.start();

      final events = transport.advanceByTicks(960);

      expect(events.map((event) => event.note.id), ['n3']);
      expect(transport.isPlaying, isFalse);
      expect(transport.localTick, 1920);
    });

    test('dispatches only audible tracks when solo or mute is active', () {
      const arrangement = MusicArrangement(
        id: 'mix',
        songId: 'song',
        name: 'Mixer',
        loopEndTick: 960,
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
        ],
        notes: [
          ArrangementNote(
            id: 'bass_event',
            trackId: 'bass',
            startTick: 0,
            durationTicks: 240,
            midi: 36,
          ),
          ArrangementNote(
            id: 'melody_event',
            trackId: 'melody',
            startTick: 0,
            durationTicks: 240,
            midi: 60,
          ),
        ],
      );
      final transport = ArrangementTransport(arrangement);
      transport.start();

      final events = transport.advanceByTicks(1);

      expect(events.map((event) => event.note.id), ['bass_event']);
    });

    test('muting percussion keeps bass, harmony and melody audible', () {
      const arrangement = MusicArrangement(
        id: 'muted-drums',
        songId: 'song',
        name: 'Backing mix',
        loopEndTick: 960,
        tracks: [
          ArrangementTrack(
            id: 'percussion',
            name: 'Drums',
            kind: ArrangementTrackKind.percussion,
            muted: true,
          ),
          ArrangementTrack(
            id: 'bass',
            name: 'Bass',
            kind: ArrangementTrackKind.bass,
          ),
          ArrangementTrack(
            id: 'harmony',
            name: 'Harmony',
            kind: ArrangementTrackKind.chords,
          ),
          ArrangementTrack(
            id: 'melody',
            name: 'Melody',
            kind: ArrangementTrackKind.melody,
          ),
        ],
        notes: [
          ArrangementNote(
            id: 'kick',
            trackId: 'percussion',
            startTick: 0,
            durationTicks: 120,
            midi: 36,
          ),
          ArrangementNote(
            id: 'bass',
            trackId: 'bass',
            startTick: 0,
            durationTicks: 240,
            midi: 36,
          ),
          ArrangementNote(
            id: 'chord',
            trackId: 'harmony',
            startTick: 0,
            durationTicks: 480,
            midi: 60,
          ),
          ArrangementNote(
            id: 'lead',
            trackId: 'melody',
            startTick: 0,
            durationTicks: 240,
            midi: 72,
          ),
        ],
      );
      final transport = ArrangementTransport(arrangement);
      transport.start();

      final events = transport.advanceByTicks(1);

      expect(events.map((event) => event.note.id), ['bass', 'chord', 'lead']);
    });

    test('can query events without advancing transport state', () {
      final transport = ArrangementTransport(fixture());

      final events = transport.eventsBetween(0, 960);

      expect(events.map((note) => note.id), ['n0', 'n1']);
      expect(transport.localTick, 0);
      expect(transport.absoluteTick, 0);
    });

    test('rejects seeks outside the loop range', () {
      final transport = ArrangementTransport(fixture());

      expect(() => transport.seek(1920), throwsRangeError);
      expect(() => transport.seek(-1), throwsRangeError);
    });
    test('dispatches percussion, bass, harmony and melody in parallel', () {
      const arrangement = MusicArrangement(
        id: 'parallel-parts',
        songId: 'song',
        name: 'Parallel parts',
        loopEndTick: 960,
        tracks: [
          ArrangementTrack(
            id: 'percussion',
            name: 'Drums',
            kind: ArrangementTrackKind.percussion,
          ),
          ArrangementTrack(
            id: 'bass',
            name: 'Bass',
            kind: ArrangementTrackKind.bass,
          ),
          ArrangementTrack(
            id: 'harmony',
            name: 'Harmony',
            kind: ArrangementTrackKind.chords,
          ),
          ArrangementTrack(
            id: 'melody',
            name: 'Melody',
            kind: ArrangementTrackKind.melody,
          ),
        ],
        notes: [
          ArrangementNote(
            id: 'drum_hit',
            trackId: 'percussion',
            startTick: 0,
            durationTicks: 120,
            midi: 36,
          ),
          ArrangementNote(
            id: 'bass_note',
            trackId: 'bass',
            startTick: 0,
            durationTicks: 480,
            midi: 36,
          ),
          ArrangementNote(
            id: 'chord_tone',
            trackId: 'harmony',
            startTick: 0,
            durationTicks: 480,
            midi: 60,
          ),
          ArrangementNote(
            id: 'lead_note',
            trackId: 'melody',
            startTick: 0,
            durationTicks: 240,
            midi: 72,
          ),
        ],
      );
      final transport = ArrangementTransport(arrangement);
      transport.start();

      final events = transport.advanceByTicks(1);

      expect(events.map((event) => event.note.trackId).toSet(), {
        'percussion',
        'bass',
        'harmony',
        'melody',
      });
      expect(events, hasLength(4));
      expect(events.every((event) => event.absoluteTick == 0), isTrue);
    });
  });
}
