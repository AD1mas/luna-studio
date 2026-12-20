import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music_space/arrangement.dart';
import 'package:luna_studio/music_space/midi_export.dart';
import 'package:luna_studio/music_space/soundfont_bank.dart';

void main() {
  group('ArrangementMidiCodec', () {
    test('writes a format-1 MIDI file with Luma PPQ and tempo', () {
      const arrangement = MusicArrangement(
        id: 'midi', songId: 'song', name: 'MIDI export', bpm: 120,
        meterNumerator: 4, meterDenominator: 4, loopEndTick: 1920,
        tracks: [
          ArrangementTrack(id: 'bass', name: 'Bass', kind: ArrangementTrackKind.bass),
          ArrangementTrack(id: 'percussion', name: 'Drums', kind: ArrangementTrackKind.percussion),
        ],
        notes: [
          ArrangementNote(id: 'bass-note', trackId: 'bass', startTick: 0, durationTicks: 960, midi: 40, velocity: .8),
          ArrangementNote(id: 'kick', trackId: 'percussion', startTick: 0, durationTicks: 120, midi: 36, velocity: 1),
        ],
      );
      final midi = ArrangementMidiCodec.encode(arrangement);
      expect(midi.take(4), [0x4D, 0x54, 0x68, 0x64]);
      expect(midi.sublist(8, 10), [0, 1]);
      expect(midi.sublist(10, 12), [0, 3]);
      expect(midi.sublist(12, 14), [0x03, 0xC0]);
      expect(midi, containsAllInOrder([0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]));
      expect(midi, containsAllInOrder([0xFF, 0x58, 0x04, 4, 2, 24, 8]));
      expect(midi, containsAllInOrder([0xFF, 0x21, 0x01, 0]));
      expect(midi, containsAllInOrder([0xFF, 0x21, 0x01, 1]));
      expect(midi, containsAllInOrder([0xC0, 32]));
      expect(midi, containsAllInOrder([0xC9, 0]));
      expect(midi, containsAllInOrder([0x90, 40, 102]));
      expect(midi, containsAllInOrder([0x99, 36, 127]));
      expect(midi, containsAllInOrder([0x80, 40, 0]));
      expect(midi, containsAllInOrder([0x89, 36, 0]));
    });

    test('assigns an independent MIDI port to every active arrangement track', () {
      const arrangement = MusicArrangement(
        id: 'channels', songId: 'song', name: 'Channels', loopEndTick: 960,
        tracks: [
          ArrangementTrack(id: 'drums', name: 'Drums', kind: ArrangementTrackKind.percussion),
          ArrangementTrack(id: 'one', name: 'One', kind: ArrangementTrackKind.melody),
          ArrangementTrack(id: 'two', name: 'Drums 2', kind: ArrangementTrackKind.percussion),
        ],
        notes: [
          ArrangementNote(id: 'd', trackId: 'drums', startTick: 0, durationTicks: 120, midi: 36),
          ArrangementNote(id: 'a', trackId: 'one', startTick: 0, durationTicks: 120, midi: 60),
          ArrangementNote(id: 'b', trackId: 'two', startTick: 0, durationTicks: 120, midi: 36),
        ],
      );
      expect(ArrangementMidiCodec.channelMap(arrangement), {
        'drums': 9, 'one': 16, 'two': 41,
      });
    });

    test('does not allocate ports for empty tracks', () {
      const arrangement = MusicArrangement(
        id: 'empty-track', songId: 'song', name: 'Empty track', loopEndTick: 960,
        tracks: [
          ArrangementTrack(id: 'empty', name: 'Empty', kind: ArrangementTrackKind.melody),
          ArrangementTrack(id: 'active', name: 'Active', kind: ArrangementTrackKind.percussion),
        ],
        notes: [
          ArrangementNote(id: 'kick', trackId: 'active', startTick: 0, durationTicks: 120, midi: 36),
        ],
      );
      expect(ArrangementMidiCodec.channelMap(arrangement), {'active': 9});
    });


    test('does not route zero-velocity notes as audible tracks', () {
      const arrangement = MusicArrangement(
        id: 'silent', songId: 'song', name: 'Silent', loopEndTick: 960,
        tracks: [ArrangementTrack(id: 'silent-track', name: 'Silent', kind: ArrangementTrackKind.melody)],
        notes: [ArrangementNote(id: 'silent-note', trackId: 'silent-track', startTick: 0, durationTicks: 120, midi: 60, velocity: 0)],
      );
      expect(ArrangementMidiCodec.channelMap(arrangement), isEmpty);
      final midi = ArrangementMidiCodec.encode(arrangement);
      expect(midi, isNot(contains(0x90)));
    });

    test('encodes custom SoundFont bank select and program values', () {
      const arrangement = MusicArrangement(
        id: 'preset', songId: 'song', name: 'Preset', loopEndTick: 960,
        tracks: [ArrangementTrack(id: 'melody', name: 'Melody', kind: ArrangementTrackKind.melody)],
        notes: [ArrangementNote(id: 'note', trackId: 'melody', startTick: 0, durationTicks: 240, midi: 64)],
      );
      final midi = ArrangementMidiCodec.encode(arrangement, presets: const {
        'melody': Preset(name: 'Warm Pad', program: 89, bankMSB: 4, bankLSB: 7),
      });
      expect(midi, containsAllInOrder([0xB0, 0, 4, 0x00, 0xB0, 32, 7, 0xC0, 89]));
    });

    test('offsets note events to the arrangement loop start', () {
      const arrangement = MusicArrangement(
        id: 'loop', songId: 'song', name: 'Loop offset',
        loopStartTick: 480, loopEndTick: 1920,
        tracks: [ArrangementTrack(id: 'melody', name: 'Melody', kind: ArrangementTrackKind.melody)],
        notes: [ArrangementNote(id: 'note', trackId: 'melody', startTick: 960, durationTicks: 240, midi: 64)],
      );
      final midi = ArrangementMidiCodec.encode(arrangement);
      expect(midi, containsAllInOrder([0x83, 0x60, 0x90, 64, 102]));
    });

    test('clips notes crossing the loop boundary so no voice is left hanging', () {
      const arrangement = MusicArrangement(
        id: 'crossing', songId: 'song', name: 'Crossing', loopEndTick: 960,
        tracks: [ArrangementTrack(id: 'melody', name: 'Melody', kind: ArrangementTrackKind.melody)],
        notes: [ArrangementNote(id: 'note', trackId: 'melody', startTick: 840, durationTicks: 240, midi: 64)],
      );
      final midi = ArrangementMidiCodec.encode(arrangement);
      expect(midi, containsAllInOrder([0x86, 0x28, 0x90, 64, 102, 0x78, 0x80, 64, 0]));
    });

    test('rejects invalid arrangements rather than emitting malformed MIDI', () {
      const arrangement = MusicArrangement(
        id: 'invalid', songId: 'song', name: 'Invalid', loopEndTick: 960,
        tracks: [],
        notes: [ArrangementNote(id: 'orphan', trackId: 'missing', startTick: 0, durationTicks: 120, midi: 60)],
      );
      expect(() => ArrangementMidiCodec.encode(arrangement), throwsArgumentError);
    });
  });
}
