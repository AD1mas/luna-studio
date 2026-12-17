import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';

import 'arrangement.dart';

/// Realtime arrangement playback. Notes are scheduled against SoLoud's
/// absolute engine clock; Dart timers only keep a short scheduling window full.
class ArrangementAudioBackend {
  SoLoud? _engineInstance;
  SoLoud get _engine => _engineInstance ??= SoLoud.instance;
  final Map<String, AudioSource> _sources = {};
  final List<SoundHandle> _handles = [];

  Timer? _scheduler;
  MusicArrangement? _arrangement;
  bool _looping = true;
  bool _playing = false;
  bool _scheduling = false;
  bool _schedulingComplete = false;
  Duration _baseTime = Duration.zero;
  int _startTick = 0;
  int _nextLocalTick = 0;
  int _nextOffsetTick = 0;
  int _noteCursor = 0;
  int _lastPositionTick = 0;
  int _requestId = 0;
  double _masterVolume = 1;
  List<ArrangementNote> _orderedNotes = const [];

  static const _lookAhead = Duration(milliseconds: 500);
  static const _scheduleInterval = Duration(milliseconds: 40);
  static const _startLead = Duration(milliseconds: 180);

  bool get isPlaying => _playing;

  int get positionTick {
    final arrangement = _arrangement;
    if (!_playing || arrangement == null || _baseTime == Duration.zero) {
      return _lastPositionTick;
    }
    final elapsed = _engine.getEngineTime() - _baseTime;
    if (elapsed.isNegative) return _startTick;
    final absoluteOffset = _ticksForDuration(elapsed, arrangement.bpm);
    final absolute = _startTick + absoluteOffset;
    if (_looping) {
      final length = arrangement.loopEndTick - arrangement.loopStartTick;
      return arrangement.loopStartTick +
          ((absolute - arrangement.loopStartTick) % length);
    }
    return absolute.clamp(
      arrangement.loopStartTick,
      arrangement.loopEndTick,
    );
  }

  Future<void> _ensureInitialized() async {
    final engine = _engine;
    if (!engine.isInitialized) {
      await engine.init(
        bufferSize: 512,
        lowLatency: true,
      );
    }
    engine.setMaxActiveVoiceCount(256);
    engine.setGlobalVolume(_masterVolume);
  }

  Future<AudioSource> _sourceFor(
    ArrangementTrack track,
    ArrangementNote note,
  ) async {
    final key = track.kind == ArrangementTrackKind.percussion
        ? 'drum_${note.midi}'
        : '${track.kind.name}_${note.midi}';
    final existing = _sources[key];
    if (existing != null) return existing;

    late final AudioSource source;
    if (track.kind == ArrangementTrackKind.percussion) {
      source = await _engine.loadMem(
        'luna_$key.wav',
        _drumSample(note.midi),
        mode: LoadMode.memory,
      );
    } else {
      final waveform = switch (track.kind) {
        ArrangementTrackKind.bass => WaveForm.sin,
        ArrangementTrackKind.chords => WaveForm.triangle,
        ArrangementTrackKind.melody => WaveForm.fSaw,
        _ => WaveForm.triangle,
      };
      source = await _engine.loadWaveform(waveform, false, 1, 0);
      _engine.setWaveformFreq(source, _frequency(note.midi));
    }
    _sources[key] = source;
    return source;
  }

  Future<void> _prepareSources(MusicArrangement arrangement) async {
    final tracks = {for (final track in arrangement.tracks) track.id: track};
    final needed = <String>{};
    for (final note in arrangement.notes) {
      final track = tracks[note.trackId];
      if (track == null || !arrangement.isTrackAudible(track.id)) continue;
      final key = track.kind == ArrangementTrackKind.percussion
          ? 'drum_${note.midi}'
          : '${track.kind.name}_${note.midi}';
      if (!needed.add(key)) continue;
      await _sourceFor(track, note);
    }
  }

  Future<void> start(
    MusicArrangement arrangement, {
    bool looping = true,
    int? fromTick,
    double masterVolume = 1,
  }) async {
    if (!arrangement.isValid) {
      throw ArgumentError('Некоректне аранжування.');
    }
    if (!masterVolume.isFinite || masterVolume < 0 || masterVolume > 1) {
      throw ArgumentError.value(masterVolume, 'masterVolume');
    }
    await stop();
    final request = ++_requestId;
    await _ensureInitialized();
    if (request != _requestId) return;
    await _prepareSources(arrangement);
    if (request != _requestId) return;

    _arrangement = arrangement;
    _looping = looping;
    _startTick = (fromTick ?? arrangement.loopStartTick).clamp(
      arrangement.loopStartTick,
      arrangement.loopEndTick - 1,
    );
    _lastPositionTick = _startTick;
    _nextLocalTick = _startTick;
    _nextOffsetTick = 0;
    _noteCursor = 0;
    _schedulingComplete = false;
    _orderedNotes = arrangement.notes.toList()
      ..sort((a, b) => a.startTick.compareTo(b.startTick));
    _masterVolume = masterVolume;
    _engine.setGlobalVolume(_masterVolume);
    _baseTime = _engine.getEngineTime() + _startLead;
    _playing = true;

    _resetNoteCursor(_nextLocalTick);
    await _scheduleAhead();
    _scheduler = Timer.periodic(_scheduleInterval, (_) {
      unawaited(_scheduleAhead());
    });
  }

  Future<void> _scheduleAhead() async {
    if (!_playing || _scheduling) return;
    final arrangement = _arrangement;
    if (arrangement == null) return;
    _scheduling = true;
    try {
      final elapsed = _engine.getEngineTime() - _baseTime;
      final currentOffset = elapsed.isNegative
          ? 0
          : _ticksForDuration(elapsed, arrangement.bpm);
      if (!_schedulingComplete) {
        final lookAheadTicks = _ticksForDuration(
          _lookAhead,
          arrangement.bpm,
        );
        await _scheduleUntil(currentOffset + lookAheadTicks);
      }
      if (!_looping &&
          !elapsed.isNegative &&
          currentOffset >= arrangement.loopEndTick - _startTick) {
        _lastPositionTick = arrangement.loopEndTick;
        _playing = false;
        _scheduler?.cancel();
        _scheduler = null;
      }
      if (_handles.length > 256) {
        _handles.removeWhere((handle) => !_engine.getIsValidVoiceHandle(handle));
      }
    } finally {
      _scheduling = false;
    }
  }

  Future<void> _scheduleUntil(int targetOffset) async {
    final arrangement = _arrangement!;
    final tracks = {for (final track in arrangement.tracks) track.id: track};
    while (_nextOffsetTick < targetOffset && !_schedulingComplete) {
      final chunkStart = _nextLocalTick;
      final offsetStart = _nextOffsetTick;
      final available = arrangement.loopEndTick - chunkStart;
      final step = min(targetOffset - _nextOffsetTick, available);
      if (step <= 0) break;
      final chunkEnd = chunkStart + step;

      while (_noteCursor < _orderedNotes.length &&
          _orderedNotes[_noteCursor].startTick < chunkEnd) {
        final note = _orderedNotes[_noteCursor++];
        if (note.startTick < chunkStart) continue;
        final track = tracks[note.trackId];
        if (track == null ||
            !arrangement.isTrackAudible(track.id) ||
            note.velocity <= 0 ||
            track.volume <= 0) {
          continue;
        }
        final source = _sources[_sourceKey(track, note)];
        if (source == null) continue;
        final noteOffset = offsetStart + note.startTick - chunkStart;
        final atTime = _baseTime +
            _durationForTicks(noteOffset, arrangement.bpm);
        final duration = _durationForTicks(
          note.durationTicks,
          arrangement.bpm,
        );
        final targetVolume = note.velocity * track.volume * .32;
        final handle = _engine.playScheduled(
          source,
          atTime,
          duration: duration,
          volume: 0,
        );
        _engine.fadeScheduled(
          handle,
          atTime,
          targetVolume,
          Duration(
            milliseconds: track.kind == ArrangementTrackKind.percussion
                ? 2
                : 8,
          ),
        );
        final preferredRelease = Duration(
          milliseconds: track.kind == ArrangementTrackKind.percussion
              ? 5
              : 18,
        );
        final release = Duration(
          microseconds: min(
            preferredRelease.inMicroseconds,
            max(1000, duration.inMicroseconds ~/ 3),
          ),
        );
        _engine.fadeScheduled(
          handle,
          atTime + duration - release,
          0,
          release,
          thenStop: true,
        );
        _handles.add(handle);
      }

      _nextLocalTick = chunkEnd;
      _nextOffsetTick += step;
      if (_nextLocalTick >= arrangement.loopEndTick) {
        if (_looping) {
          _nextLocalTick = arrangement.loopStartTick;
          _resetNoteCursor(_nextLocalTick);
        } else {
          _schedulingComplete = true;
        }
      }
    }
  }

  String _sourceKey(ArrangementTrack track, ArrangementNote note) =>
      track.kind == ArrangementTrackKind.percussion
      ? 'drum_${note.midi}'
      : '${track.kind.name}_${note.midi}';

  void _resetNoteCursor(int tick) {
    _noteCursor = 0;
    while (_noteCursor < _orderedNotes.length &&
        _orderedNotes[_noteCursor].startTick < tick) {
      _noteCursor++;
    }
  }

  Future<int> pause() async {
    final tick = positionTick;
    await stop();
    _lastPositionTick = tick;
    return tick;
  }

  Future<void> stop() async {
    _requestId++;
    _scheduler?.cancel();
    _scheduler = null;
    _playing = false;
    _schedulingComplete = false;
    final engine = _engineInstance;
    if (engine != null && engine.isInitialized && _handles.isNotEmpty) {
      final handles = List<SoundHandle>.of(_handles);
      _handles.clear();
      final now = engine.getEngineTime();
      for (final handle in handles) {
        try {
          if (engine.getIsValidVoiceHandle(handle)) {
            engine.fadeScheduled(
              handle,
              now,
              0,
              const Duration(milliseconds: 6),
              thenStop: true,
            );
          }
        } catch (_) {
          // A voice may have naturally ended before the fade was scheduled.
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 8));
    } else {
      _handles.clear();
    }
    final arrangement = _arrangement;
    _lastPositionTick = arrangement?.loopStartTick ?? 0;
  }

  Future<void> setMasterVolume(double volume) async {
    if (!volume.isFinite || volume < 0 || volume > 1) {
      throw ArgumentError.value(volume, 'volume');
    }
    _masterVolume = volume;
    final engine = _engineInstance;
    if (engine != null && engine.isInitialized) {
      engine.setGlobalVolume(_masterVolume);
    }
  }

  Future<void> auditionNote(int midi, {double volume = .75}) async {
    await _ensureInitialized();
    final track = const ArrangementTrack(
      id: 'audition',
      name: 'Нота',
      kind: ArrangementTrackKind.melody,
    );
    final note = ArrangementNote(
      id: 'audition_$midi',
      trackId: track.id,
      startTick: 0,
      durationTicks: 960,
      midi: midi,
    );
    final source = await _sourceFor(track, note);
    final atTime = _engine.getEngineTime() + const Duration(milliseconds: 40);
    final handle = _engine.playScheduled(
      source,
      atTime,
      duration: const Duration(milliseconds: 650),
      volume: 0,
    );
    _engine.fadeScheduled(
      handle,
      atTime,
      volume,
      const Duration(milliseconds: 8),
    );
    _engine.fadeScheduled(
      handle,
      atTime + const Duration(milliseconds: 580),
      0,
      const Duration(milliseconds: 70),
      thenStop: true,
    );
    _handles.add(handle);
  }

  Future<void> dispose() async {
    await stop();
    final engine = _engineInstance;
    if (engine != null && engine.isInitialized) {
      for (final source in _sources.values) {
        try {
          await engine.disposeSource(source);
        } catch (_) {
          // The engine may already have reclaimed a source.
        }
      }
    }
    _sources.clear();
  }

  static int _ticksForDuration(Duration duration, int bpm) =>
      duration.inMicroseconds * bpm * defaultTicksPerQuarter ~/
      (60 * Duration.microsecondsPerSecond);

  static Duration _durationForTicks(int ticks, int bpm) => Duration(
    microseconds: (ticks *
            60 *
            Duration.microsecondsPerSecond /
            (bpm * defaultTicksPerQuarter))
        .round(),
  );

  static double _frequency(int midi) =>
      440 * pow(2, (midi - 69) / 12).toDouble();

  static Uint8List _drumSample(int midi) {
    const sampleRate = 22050;
    final seconds = switch (midi) {
      36 => .22,
      38 => .16,
      _ => .065,
    };
    final frames = (sampleRate * seconds).round();
    final bytes = Uint8List(44 + frames * 2);
    final data = ByteData.sublistView(bytes);
    void word(int offset, int value) =>
        data.setUint32(offset, value, Endian.little);
    void half(int offset, int value) =>
        data.setUint16(offset, value, Endian.little);
    word(0, 0x46464952);
    word(4, 36 + frames * 2);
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
    word(40, frames * 2);

    for (var i = 0; i < frames; i++) {
      final t = i / sampleRate;
      final noise = _noise(i, midi);
      final envelope = switch (midi) {
        36 => exp(-20 * t),
        38 => exp(-25 * t),
        _ => exp(-75 * t),
      };
      final phase = 2 * pi * switch (midi) {
        36 => 62 * t + 1.5 * (1 - exp(-24 * t)) / 24,
        38 => 190 * t,
        _ => 7400 * t,
      };
      final wave = switch (midi) {
        36 => sin(phase),
        38 => noise * .78 + sin(phase) * .22,
        _ => noise * .92 + sin(phase) * .08,
      };
      final sample = (wave * envelope * 0.7 * 30000)
          .round()
          .clamp(-32768, 32767)
          .toInt();
      data.setInt16(44 + i * 2, sample, Endian.little);
    }
    return bytes;
  }

  static double _noise(int index, int seed) {
    final value = sin((index + 1) * (12.9898 + seed)) * 43758.5453;
    return (value - value.floor()) * 2 - 1;
  }
}
