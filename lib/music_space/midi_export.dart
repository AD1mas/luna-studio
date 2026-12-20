import 'dart:convert';
import 'dart:typed_data';

import 'arrangement.dart';

/// Encodes a [MusicArrangement] as a Standard MIDI File (SMF, format 1).
///
/// The arrangement remains the source of truth. This codec only translates
/// its integer-tick events into a portable MIDI representation for audio
/// backends such as SpessaSynth.
class ArrangementMidiCodec {
  const ArrangementMidiCodec._();

  static Uint8List encode(
    MusicArrangement arrangement, {
    Map<String, int> programs = const {},
  }) {
    if (!arrangement.isValid) {
      throw ArgumentError.value(arrangement, 'arrangement', 'Invalid arrangement.');
    }

    final channels = _channelsFor(arrangement);
    final endTick = arrangement.loopEndTick - arrangement.loopStartTick;
    final tracks = <List<int>>[
      _encodeTrack(_conductorEvents(arrangement), endTick),
      for (final track in arrangement.tracks)
        _encodeTrack(
          _trackEvents(
            arrangement,
            track,
            channels[track.id]!,
            programs[track.id] ?? _defaultProgram(track),
          ),
          endTick,
        ),
    ];

    final header = <int>[
      ..._ascii('MThd'),
      0, 0, 0, 6,
      0, 1,
      ..._u16(tracks.length),
      ..._u16(arrangement.ticksPerQuarter),
    ];
    final output = BytesBuilder(copy: false)..add(header);
    for (final track in tracks) {
      output
        ..add(_ascii('MTrk'))
        ..add(_u32(track.length))
        ..add(track);
    }
    return output.takeBytes();
  }

  /// Returns the MIDI channel assigned to each arrangement track.
  ///
  /// General MIDI reserves channel 10 (zero-based channel 9) for percussion.
  /// Melodic tracks are assigned the remaining channels in arrangement order.
  static Map<String, int> channelMap(MusicArrangement arrangement) =>
      Map.unmodifiable(_channelsFor(arrangement));

  static Map<String, int> _channelsFor(MusicArrangement arrangement) {
    final percussionTracks = arrangement.tracks
        .where((track) => track.kind == ArrangementTrackKind.percussion)
        .toList(growable: false);
    if (percussionTracks.length > 1) {
      throw UnsupportedError(
        'MIDI export currently supports one independently mixed percussion track.',
      );
    }

    const melodicChannels = <int>[
      0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15,
    ];
    final result = <String, int>{};
    var melodicIndex = 0;
    for (final track in arrangement.tracks) {
      if (track.kind == ArrangementTrackKind.percussion) {
        result[track.id] = 9;
      } else {
        if (melodicIndex >= melodicChannels.length) {
          throw UnsupportedError('A MIDI arrangement can use at most 15 melodic tracks.');
        }
        result[track.id] = melodicChannels[melodicIndex++];
      }
    }
    return result;
  }

  static int _defaultProgram(ArrangementTrack track) => switch (track.kind) {
    ArrangementTrackKind.bass => 32, // Acoustic Bass
    ArrangementTrackKind.chords => 24, // Nylon Guitar
    ArrangementTrackKind.melody => 48, // String Ensemble 1
    ArrangementTrackKind.percussion || ArrangementTrackKind.other => 0,
  };

  static List<_MidiEvent> _conductorEvents(MusicArrangement arrangement) {
    final microsecondsPerQuarter = 60000000 ~/ arrangement.bpm;
    final denominatorPower = switch (arrangement.meterDenominator) {
      2 => 1,
      4 => 2,
      8 => 3,
      16 => 4,
      _ => throw UnsupportedError('Unsupported MIDI time-signature denominator.'),
    };
    return [
      _MidiEvent(0, -3, [
        0xFF, 0x51, 0x03,
        (microsecondsPerQuarter >> 16) & 0xFF,
        (microsecondsPerQuarter >> 8) & 0xFF,
        microsecondsPerQuarter & 0xFF,
      ]),
      _MidiEvent(0, -2, [
        0xFF, 0x58, 0x04,
        arrangement.meterNumerator,
        denominatorPower,
        24,
        8,
      ]),
    ];
  }

  static List<_MidiEvent> _trackEvents(
    MusicArrangement arrangement,
    ArrangementTrack track,
    int channel,
    int program,
  ) {
    if (program < 0 || program > 127) {
      throw RangeError.range(program, 0, 127, 'program');
    }
    final events = <_MidiEvent>[
      _MidiEvent(0, -4, [
        0xFF,
        0x03,
        ..._variableLength(utf8.encode(track.name).length),
        ...utf8.encode(track.name),
      ]),
      _MidiEvent(0, -3, [0xC0 | channel, program]),
      _MidiEvent(
        0,
        -2,
        [0xB0 | channel, 7, _initialVolume(arrangement, track)],
      ),
      _MidiEvent(0, -1, [0xB0 | channel, 10, 64]),
    ];

    for (final note in arrangement.notes.where((note) => note.trackId == track.id)) {
      final start = note.startTick - arrangement.loopStartTick;
      final end = start + note.durationTicks;
      final velocity = (note.velocity * 127).round().clamp(1, 127);
      events
        ..add(_MidiEvent(start, 1, [
          0x90 | channel,
          note.midi,
          velocity,
        ]))
        ..add(_MidiEvent(end, 0, [
          0x80 | channel,
          note.midi,
          0,
        ]));
    }
    return events;
  }

  static int _initialVolume(
    MusicArrangement arrangement,
    ArrangementTrack track,
  ) {
    if (!arrangement.isTrackAudible(track.id)) return 0;
    return (track.volume * 127).round().clamp(0, 127);
  }

  static List<int> _encodeTrack(List<_MidiEvent> events, int endTick) {
    events.sort((a, b) {
      final tickOrder = a.tick.compareTo(b.tick);
      return tickOrder != 0 ? tickOrder : a.order.compareTo(b.order);
    });

    final output = BytesBuilder(copy: false);
    var previousTick = 0;
    for (final event in events) {
      if (event.tick < previousTick || event.tick > endTick) {
        throw StateError('MIDI event falls outside the arrangement loop.');
      }
      output
        ..add(_variableLength(event.tick - previousTick))
        ..add(event.bytes);
      previousTick = event.tick;
    }
    output
      ..add(_variableLength(endTick - previousTick))
      ..add(const [0xFF, 0x2F, 0x00]);
    return output.takeBytes();
  }

  static List<int> _variableLength(int value) {
    if (value < 0 || value > 0x0FFFFFFF) {
      throw RangeError.range(value, 0, 0x0FFFFFFF, 'MIDI delta time');
    }
    var buffer = value & 0x7F;
    final bytes = <int>[];
    while ((value >>= 7) > 0) {
      buffer <<= 8;
      buffer |= ((value & 0x7F) | 0x80);
    }
    while (true) {
      bytes.add(buffer & 0xFF);
      if ((buffer & 0x80) != 0) {
        buffer >>= 8;
      } else {
        break;
      }
    }
    return bytes;
  }

  static List<int> _ascii(String value) => value.codeUnits;

  static List<int> _u16(int value) => [
    (value >> 8) & 0xFF,
    value & 0xFF,
  ];

  static List<int> _u32(int value) => [
    (value >> 24) & 0xFF,
    (value >> 16) & 0xFF,
    (value >> 8) & 0xFF,
    value & 0xFF,
  ];
}

class _MidiEvent {
  final int tick;
  final int order;
  final List<int> bytes;

  const _MidiEvent(this.tick, this.order, this.bytes);
}
