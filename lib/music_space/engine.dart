import 'dart:math';
import 'dart:typed_data';

import '../music/music.dart';

enum BackingStyle { acoustic, rock, ballad, blues }

class BackingTrack {
  final Uint8List wav;
  final Duration duration;
  final int eventCount;
  const BackingTrack(this.wav, this.duration, this.eventCount);
}

class _Event {
  final double start, duration, velocity;
  final int midi, kind;
  const _Event(this.start, this.duration, this.midi, this.velocity, this.kind);
}

/// Renders the complete arrangement into one PCM stream to keep parts synchronized.
class BackingTrackEngine {
  static const sampleRate = 22050;

  static List<Chord> parseProgression(String input) {
    final tokens = input
        .replaceAll(',', ' ')
        .replaceAll('|', ' ')
        .split(RegExp(r'\s+'))
        .where((v) => v.trim().isNotEmpty);
    final chords = <Chord>[];
    for (final token in tokens) {
      final chord = Chord.parse(token);
      if (chord == null)
        throw FormatException('Не вдалося розпізнати акорд: $token');
      chords.add(chord);
    }
    if (chords.isEmpty) throw const FormatException('Додай хоча б один акорд.');
    if (chords.length > 12)
      throw const FormatException('Поки можна використати до 12 акордів.');
    return chords;
  }

  static BackingTrack render({
    required List<Chord> chords,
    required int bpm,
    required int beatsPerBar,
    required BackingStyle style,
    int barsPerChord = 2,
  }) {
    if (bpm < 40 || bpm > 220) throw ArgumentError.value(bpm, 'bpm');
    if (beatsPerBar < 3 || beatsPerBar > 7)
      throw ArgumentError.value(beatsPerBar, 'beatsPerBar');
    final beat = 60 / bpm;
    final totalBeats = chords.length * barsPerChord * beatsPerBar;
    final duration = totalBeats * beat;
    if (duration > 100) throw ArgumentError('Трек задовгий.');
    final events = <_Event>[];

    for (var chordIndex = 0; chordIndex < chords.length; chordIndex++) {
      final chord = chords[chordIndex];
      final chordStartBeat = chordIndex * barsPerChord * beatsPerBar;
      final root = 36 + chord.root;
      final fifth = 36 + (chord.root + 7) % 12;
      for (var bar = 0; bar < barsPerChord; bar++) {
        for (var b = 0; b < beatsPerBar; b++) {
          final at = (chordStartBeat + bar * beatsPerBar + b) * beat;
          final strong = b == 0 || (beatsPerBar == 4 && b == 2);
          final bassOn = style == BackingStyle.ballad
              ? b == 0 || b == beatsPerBar ~/ 2
              : style == BackingStyle.blues
              ? b == 0 || b == 2 % beatsPerBar
              : strong;
          if (bassOn)
            events.add(_Event(at, beat * .82, b == 0 ? root : fifth, .62, 0));

          final chordOn = switch (style) {
            BackingStyle.acoustic => true,
            BackingStyle.rock => strong,
            BackingStyle.ballad => b == 0 || b == beatsPerBar ~/ 2,
            BackingStyle.blues => b == 0 || b == 2 % beatsPerBar,
          };
          if (chordOn) {
            final pitches = chord.tones.take(4).toList();
            for (var i = 0; i < pitches.length; i++) {
              events.add(
                _Event(
                  at + (style == BackingStyle.acoustic ? i * .012 : 0),
                  beat * (style == BackingStyle.ballad ? 1.55 : .72),
                  48 + pitches[i],
                  style == BackingStyle.rock ? .34 : .29,
                  1,
                ),
              );
            }
          }

          // A separate upper-register phrase makes this feel like a backing
          // arrangement. Meter sets the beat grid; style changes its character.
          final chordTones = chord.tones;
          final leadPitch = 72 + chordTones[(b + bar) % chordTones.length];
          switch (style) {
            case BackingStyle.acoustic:
              if (b.isEven || beatsPerBar <= 3) {
                events.add(
                  _Event(at + beat * .18, beat * .42, leadPitch, .24, 5),
                );
              }
            case BackingStyle.rock:
              if (b == 0 || b.isEven) {
                events.add(
                  _Event(at + beat * .08, beat * .3, leadPitch - 12, .32, 5),
                );
              }
            case BackingStyle.ballad:
              if (b == 0 || b == beatsPerBar ~/ 2) {
                events.add(
                  _Event(at + beat * .12, beat * .7, leadPitch + 12, .22, 5),
                );
              }
            case BackingStyle.blues:
              if (b.isOdd) {
                final blueNote =
                    72 + chord.root + [0, 3, 5, 6, 7, 10][(b + bar) % 6];
                events.add(
                  _Event(at + beat * .16, beat * .48, blueNote, .27, 5),
                );
              }
          }

          final kick = b == 0 || (beatsPerBar >= 4 && b == beatsPerBar ~/ 2);
          final snare = beatsPerBar >= 4
              ? (b == 1 || b == beatsPerBar - 1)
              : (beatsPerBar == 3 && b == 2);
          final percussionOn =
              style != BackingStyle.ballad || b == 0 || b.isEven;
          if (percussionOn) {
            if (kick) events.add(_Event(at, .16, 0, .52, 2));
            if (snare) events.add(_Event(at, .13, 0, .34, 3));
            if (style != BackingStyle.ballad) {
              events.add(_Event(at, .045, 0, .14, 4));
            } else if (b.isEven) {
              events.add(_Event(at, .045, 0, .07, 4));
            }
          }
        }
      }
    }

    final frames = (duration * sampleRate).ceil();
    final mix = Float64List(frames);
    for (final event in events) {
      final start = (event.start * sampleRate).round();
      final length = min((event.duration * sampleRate).round(), frames - start);
      if (length <= 0) continue;
      final frequency = switch (event.kind) {
        2 => 58.0,
        3 => 185.0,
        4 => 7200.0,
        _ => 440 * pow(2, (event.midi - 69) / 12),
      };
      for (var i = 0; i < length; i++) {
        final t = i / sampleRate;
        final progress = i / length;
        final attack = min(1.0, t / .008).toDouble();
        final release = pow(
          max(0.0, 1 - progress),
          event.kind == 1 ? 1.7 : 2.4,
        ).toDouble();
        final phase = 2 * pi * frequency * t;
        final wave = switch (event.kind) {
          2 => sin(phase * (1 + 3 * exp(-28 * t))) * exp(-18 * t),
          3 =>
            (sin(phase) * .45 + sin(phase * 2.7) * .2 + _noise(i) * .5) *
                exp(-22 * t),
          4 => (_noise(i) * .7 + sin(phase) * .3) * exp(-55 * t),
          1 => sin(phase) + .22 * sin(phase * 2) + .08 * sin(phase * 3),
          5 => sin(phase) + .32 * sin(phase * 2) + .12 * sin(phase * 3),
          _ => sin(phase) + .18 * sin(phase * 2),
        };
        mix[start + i] =
            mix[start + i] +
            (wave * attack * release * event.velocity).toDouble();
      }
    }

    var peak = 0.0;
    for (final value in mix) {
      peak = max(peak, value.abs());
    }
    // Normalize quiet arrangements upward while keeping the peak below clipping.
    final gain = peak > 0 ? .88 / peak : 1.0;
    final pcmBytes = frames * 2;
    final data = ByteData(44 + pcmBytes);
    void word(int offset, int value) =>
        data.setUint32(offset, value, Endian.little);
    void half(int offset, int value) =>
        data.setUint16(offset, value, Endian.little);
    word(0, 0x46464952);
    word(4, 36 + pcmBytes);
    word(8, 0x45564157);
    word(12, 0x20746d66);
    word(16, 16);
    half(20, 1);
    half(22, 1);
    word(24, sampleRate);
    word(28, sampleRate * 2);
    half(32, 2);
    half(34, 16);
    word(36, 0x61746164);
    word(40, pcmBytes);
    for (var i = 0; i < frames; i++) {
      final sample = (mix[i] * gain * 30000)
          .round()
          .clamp(-32768, 32767)
          .toInt();
      data.setInt16(44 + i * 2, sample, Endian.little);
    }
    return BackingTrack(
      data.buffer.asUint8List(),
      Duration(milliseconds: (duration * 1000).round()),
      events.length,
    );
  }

  static double _noise(int i) {
    final x = sin((i + 1) * 12.9898) * 43758.5453;
    return (x - x.floor()) * 2 - 1;
  }
}
