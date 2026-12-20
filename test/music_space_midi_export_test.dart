import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music_space/arrangement.dart';
import 'package:luna_studio/music_space/midi_export.dart';

void main() {
  group('ArrangementMidiCodec', () {
    test('writes a format-1 MIDI file with Luma PPQ and tempo', () {
      const arrangement = MusicArrangement(
        id: 'midi',
        songId: 'song',
        name: 'MIDI export',
        bpm: 120,
        meterNumerator: 4,
        meterDenominator: 4,
        loopEndTick: 1920,
        tracks: [
          ArrangementTrack(
            id: 'bass',
            name: 'Bass',
            kind: ArrangementTrackKind.bass,
          ),
          ArrangementTrack(
            id: 'percussion',
            name: 'Drums',
            kind: ArrangementTrackKind.percussion,
          ),
        ],
        notes: [
          ArrangementNote(
            id: 'bass-note',
            trackId: 'bass',
            startTick: 0,
            durationTicks: 960,
            midi: 40,
            velocity: .8,
          ),
          ArrangementNote(
            id: 'kick',
            trackId: 'percussion',
            startTick: 0,
            durationTicks: 120,
            midi: 36,
            velocity: 1,
          ),
        ],
      );

      final midi = ArrangementMidiCodec.encode(arrangement);

      expect(midi.take(4), [0x4D, 0x54, 0x68, 0x64]);
      expect(midi.sublist(8, 10), [0, 1]);
      expect(midi.sublist(10, 12), [0, 3]);
      expect(midi.sublist(12, 14), [0x03, 0xC0]);
      expect(midi, containsAllInOrder([0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]));
      expect(midi, containsAllInOrder([0xFF, 0x58, 0x04, 4, 2, 24, 8]));
      expect(midi, containsAllInOrder([0xC0, 32]));
      expect(midi, containsAllInOrder([0xC9, 0]));
      expect(midi, containsAllInOrder([0x90, 40, 102]));
      expect(midi, containsAllInOrder([0x99, 36, 127]));
      expect(midi, containsAllInOrder([0x80, 40, 0]));
      expect(midi, containsAllInOrder([0x89, 36, 0]));
    });

    test('maps percussion to channel 10 and leaves it out of melodic allocation', () {
      const arrangement = MusicArrangement(
        id: 'channels',
        songId: 'song',
        name: 'Channels',
        loopEndTick: 960,
        tracks: [
          ArrangementTrack(
            id: 'drums',
            name: 'Drums',
            kind: ArrangementTrackKind.percussion,
          ),
          ArrangementTrack(
            id: 'one',
            name: 'One',
            kind: ArrangementTrackKind.melody,
          ),
          ArrangementTrack(
            id: 'two',
            name: 'Two',
            kind: ArrangementTrackKind.bass,
          ),
        ],
      );

      expect(ArrangementMidiCodec.channelMap(arrangement), {
        'drums': 9,
        'one': 0,
        'two': 1,
      });
    });

    test('offsets note events to the arrangement loop start', () {
      const arrangement = MusicArrangement(
        id: 'loop',
        songId: 'song',
        name: 'Loop offset',
        loopStartTick: 480,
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
            id: 'note',
            trackId: 'melody',
            startTick: 960,
            durationTicks: 240,
            midi: 64,
          ),
        ],
      );

      final midi = ArrangementMidiCodec.encode(arrangement);
      expect(midi, containsAllInOrder([0x83, 0x60, 0x90, 64, 102]));
    });

    test('rejects more than one separately mixed percussion track', () {
      const arrangement = MusicArrangement(
        id: 'drums',
        songId: 'song',
        name: 'Two drum buses',
        loopEndTick: 960,
        tracks: [
          ArrangementTrack(
            id: 'drums-a',
            name: 'Drums A',
            kind: ArrangementTrackKind.percussion,
          ),
          ArrangementTrack(
            id: 'drums-b',
            name: 'Drums B',
            kind: ArrangementTrackKind.percussion,
          ),
        ],
      );

      expect(
        () => ArrangementMidiCodec.encode(arrangement),
        throwsUnsupportedError,
      );
    });

    test('rejects invalid arrangements rather than emitting malformed MIDI', () {
      const arrangement = MusicArrangement(
        id: 'invalid',
        songId: 'song',
        name: 'Invalid',
        loopEndTick: 960,
        tracks: [],
        notes: [
          ArrangementNote(
            id: 'orphan',
            trackId: 'missing',
            startTick: 0,
            durationTicks: 120,
            midi: 60,
          ),
        ],
      );

      expect(
        () => ArrangementMidiCodec.encode(arrangement),
        throwsArgumentError,
      );
    });
  });
}
