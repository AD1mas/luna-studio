import 'dart:math';
import 'dart:typed_data';

import 'arrangement.dart';
import 'engine.dart';

/// Offline renderer for the event arrangement. Events remain editable and
/// independently mixable; this class only creates the preview buffer.
class ArrangementPcmRenderer {
  static const sampleRate = BackingTrackEngine.sampleRate;

  static BackingTrack render(
    MusicArrangement arrangement, {
    double masterVolume = 1,
  }) {
    if (!arrangement.isValid) {
      throw ArgumentError('Некоректне аранжування.');
    }
    if (!masterVolume.isFinite || masterVolume < 0 || masterVolume > 1) {
      throw ArgumentError.value(masterVolume, 'masterVolume');
    }

    final frames = (arrangement.durationSeconds * sampleRate).ceil();
    final mix = Float32List(frames);
    final tracks = {for (final track in arrangement.tracks) track.id: track};
    final hasSolo = arrangement.hasSoloTracks;
    final audibleTracks = {
      for (final track in arrangement.tracks)
        if (!track.muted && (!hasSolo || track.solo) && track.volume > 0)
          track.id: track,
    };
    final audible = arrangement.notes
        .where((note) {
          final track = audibleTracks[note.trackId];
          return track != null && note.velocity > 0;
        })
        .toList(growable: false);

    for (final note in audible) {
      final track = tracks[note.trackId]!;
      final start =
          ((note.startTick - arrangement.loopStartTick) *
                  60 *
                  sampleRate /
                  (arrangement.ticksPerQuarter * arrangement.bpm))
              .round();
      final length = min(
        (note.durationTicks *
                60 *
                sampleRate /
                (arrangement.ticksPerQuarter * arrangement.bpm))
            .round(),
        frames - start,
      );
      if (start < 0 || start >= frames || length <= 0) continue;

      final percussion = track.kind == ArrangementTrackKind.percussion;
      final frequency = switch (note.midi) {
        36 when percussion => 58.0,
        38 when percussion => 185.0,
        42 when percussion => 7200.0,
        _ => 440 * pow(2, (note.midi - 69) / 12),
      };
      final level = note.velocity * track.volume * masterVolume;
      final phaseStep = 2 * pi * frequency / sampleRate;
      for (var i = 0; i < length; i++) {
        final t = i / sampleRate;
        final progress = i / length;
        final attack = min(1.0, t / (percussion ? .0015 : .008));
        final decay = percussion
            ? exp(-(note.midi == 42 ? 65 : 20) * t)
            : (1 - progress) * (1 - progress);
        final phase = phaseStep * i;
        final wave = !percussion
            ? sin(phase) + .22 * sin(phase * 2) + .07 * sin(phase * 3)
            : note.midi == 36
            ? sin(phase * (1 + 3 * exp(-28 * t)))
            : note.midi == 38
            ? (sin(phase) * .5 + sin(phase * 2.7) * .2 + _noise(i) * .5)
            : (_noise(i) * .75 + sin(phase) * .25);
        mix[start + i] += wave * attack * decay * level;
      }
    }

    var peak = 0.0;
    for (final sample in mix) {
      peak = max(peak, sample.abs());
    }
    final gain = peak > .0001 ? min(1.0, .88 / peak) : 1.0;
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
      Duration(milliseconds: (arrangement.durationSeconds * 1000).round()),
      audible.length,
    );
  }

  static double _noise(int index) {
    final value = sin((index + 1) * 12.9898) * 43758.5453;
    return (value - value.floor()) * 2 - 1;
  }
}
