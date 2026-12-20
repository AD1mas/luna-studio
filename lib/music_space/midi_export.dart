import 'dart:convert';
import 'dart:typed_data';

import 'arrangement.dart';
import 'soundfont_bank.dart';

/// Encodes a Luma arrangement as a Standard MIDI File (SMF, format 1).
///
/// Each audible Luma track receives its own MIDI port. This keeps channel
/// controllers independent and allows every percussion track to use its own
/// channel 10 (zero-based channel 9) without collapsing its mixer controls.
class ArrangementMidiCodec {
  const ArrangementMidiCodec._();

  static Uint8List encode(
    MusicArrangement arrangement, {
    Map<String, int> programs = const {},
    Map<String, Preset> presets = const {},
  }) {
    if (!arrangement.isValid) {
      throw ArgumentError.value(arrangement, 'arrangement', 'Invalid arrangement.');
    }

    final channels = _channelsFor(arrangement);
    final endTick = arrangement.loopEndTick - arrangement.loopStartTick;
    final tracks = <List<int>>[
      _encodeTrack(_conductorEvents(arrangement), endTick),
      for (final track in arrangement.tracks)
        if (channels.containsKey(track.id))
          _encodeTrack(
            _trackEvents(
              arrangement,
              track,
              channels[track.id]! % 16,
              channels[track.id]! ~/ 16,
              programs[track.id] ?? presets[track.id]?.program ?? _defaultProgram(track),
              presets[track.id],
              endTick,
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

  /// Maps active track IDs to SpessaSynth's expanded channel indexes.
  ///
  /// A MIDI port contributes 16 channels. Tracks with notes are assigned
  /// ports in arrangement order; empty tracks do not consume a port.
  static Map<String, int> channelMap(MusicArrangement arrangement) =>
      Map.unmodifiable(_channelsFor(arrangement));

  static Map<String, int> _channelsFor(MusicArrangement arrangement) {
    final activeTracks = arrangement.tracks.where((track) => arrangement.notes.any(
      (note) => note.trackId == track.id && note.velocity > 0,
    )).toList(growable: false);

    if (activeTracks.length > 128) {
      throw UnsupportedError('SpessaSynth MIDI routing supports up to 128 independent MIDI ports.');
    }

    final result = <String, int>{};
    for (var port = 0; port < activeTracks.length; port++) {
      final track = activeTracks[port];
      final localChannel = track.kind == ArrangementTrackKind.percussion ? 9 : 0;
      result[track.id] = port * 16 + localChannel;
    }
    return result;
  }

  static int _defaultProgram(ArrangementTrack track) => switch (track.kind) {
    ArrangementTrackKind.bass => 32,
    ArrangementTrackKind.chords => 24,
    ArrangementTrackKind.melody => 48,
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
    int port,
    int program,
    Preset? preset,
    int endTick,
  ) {
    if (program < 0 || program > 127) {
      throw RangeError.range(program, 0, 127, 'program');
    }
    if (port < 0 || port > 127) {
      throw RangeError.range(port, 0, 127, 'MIDI port');
    }
    final channelStatus = 0xB0 | channel;
    final events = <_MidiEvent>[
      _MidiEvent(0, -6, [0xFF, 0x21, 0x01, port]),
      _MidiEvent(0, -5, [
        0xFF,
        0x03,
        ..._variableLength(utf8.encode(track.name).length),
        ...utf8.encode(track.name),
      ]),
      _MidiEvent(0, -4, [channelStatus, 0, preset?.bankMSB ?? 0]),
      _MidiEvent(0, -3, [channelStatus, 32, preset?.bankLSB ?? 0]),
      _MidiEvent(0, -2, [0xC0 | channel, program]),
      _MidiEvent(0, -1, [channelStatus, 7, _initialVolume(arrangement, track)]),
      _MidiEvent(0, 0, [channelStatus, 10, 64]),
    ];

    for (final note in arrangement.notes.where((note) => note.trackId == track.id)) {
      if (note.velocity <= 0) continue;
      final start = note.startTick - arrangement.loopStartTick;
      final end = (start + note.durationTicks).clamp(0, endTick).toInt();
      final velocity = (note.velocity * 127).round().clamp(1, 127).toInt();
      if (start >= endTick || end <= start) continue;
      events
        ..add(_MidiEvent(start, 2, [
          0x90 | channel,
          note.midi,
          velocity,
        ]))
        ..add(_MidiEvent(end, 1, [
          0x80 | channel,
          note.midi,
          0,
        ]));
    }
    return events;
  }

  static int _initialVolume(MusicArrangement arrangement, ArrangementTrack track) {
    if (!arrangement.isTrackAudible(track.id)) return 0;
    return (track.volume * 127).round().clamp(0, 127).toInt();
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
  static List<int> _u16(int value) => [(value >> 8) & 0xFF, value & 0xFF];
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
