import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_soloud/flutter_soloud.dart';

import '../music/music.dart' show strum;
import 'package:soundfont_kit/soundfont_kit.dart' show Preset;

import 'arrangement.dart';
import 'soundfont_bank.dart';

class _VoiceLayer {
  final AudioSource source;
  final double gain;
  final Duration? duration;

  const _VoiceLayer(this.source, this.gain, {this.duration});
}

/// Realtime arrangement playback. Notes are scheduled against SoLoud's
/// absolute engine clock; Dart timers only keep a short scheduling window full.
class ArrangementAudioBackend {
  SoLoud? _engineInstance;
  SoLoud get _engine => _engineInstance ??= SoLoud.instance;
  final Map<String, List<_VoiceLayer>> _sources = {};
  final Map<String, Future<List<_VoiceLayer>>> _sourceLoads = {};
  final Set<AudioSource> _ownedSources = {};
  final List<SoundHandle> _handles = [];
  final List<SoundHandle> _auditionHandles = [];
  final Map<String, Bus> _trackBuses = {};
  Bus? _fretboardBus;
  bool _fretboardAudible = true;
  final Map<String, double> _trackVolumes = {};
  final Map<String, bool> _trackAudible = {};
  final Map<SoundHandle, double> _soundFontVoiceGains = {};
  final Map<SoundHandle, String> _soundFontVoiceTracks = {};
  final Map<String, Set<SoundHandle>> _soundFontHandlesByTrack = {};
  Map<String, ArrangementTrack> _activeTracks = {};
  SoundFontBank? _soundFontBank;
  final Map<String, Preset> _trackPresets = {};

  Timer? _scheduler;
  MusicArrangement? _arrangement;
  bool _looping = true;
  bool _playing = false;
  bool _scheduling = false;
  Completer<void>? _schedulingDone;
  bool _schedulingComplete = false;
  Duration _baseTime = Duration.zero;
  int _startTick = 0;
  int _nextLocalTick = 0;
  int _nextOffsetTick = 0;
  int _noteCursor = 0;
  int _lastPositionTick = 0;
  int _requestId = 0;
  int _auditionRequestId = 0;
  double _masterVolume = 1;
  List<ArrangementNote> _orderedNotes = const [];
  Duration _lastVoiceCleanupAt = Duration.zero;
  static int _diagnosticRun = 0;
  final List<String> _diagnosticLog = [];

  String get diagnosticReport => _diagnosticLog.join('\n');

  void _logAudio(String message) {
    final line = '${DateTime.now().toIso8601String()} $message';
    _diagnosticLog.add(line);
    if (_diagnosticLog.length > 160) {
      _diagnosticLog.removeRange(0, _diagnosticLog.length - 160);
    }
    debugPrint('[LumaAudio] $line');
  }

  static const _lookAhead = Duration(milliseconds: 1400);
  static const _scheduleInterval = Duration(milliseconds: 100);
  static const _scheduleChunk = Duration(milliseconds: 250);
  static const _startLead = Duration(milliseconds: 180);
  static const _voiceCleanupInterval = Duration(milliseconds: 250);

  bool get isPlaying => _playing;

  SoundFontBank? get soundFontBank => _soundFontBank;

  Preset? presetForTrack(String trackId) => _trackPresets[trackId];

  Future<SoundFontBank> loadSoundFont(Uint8List bytes) async {
    await _ensureInitialized();
    final loaded = await SoundFontBank.load(bytes);
    final previous = _soundFontBank;
    _soundFontBank = loaded;
    _trackPresets.clear();
    if (previous != null) await previous.dispose();
    return loaded;
  }

  void setTrackPreset(String trackId, Preset? preset) {
    if (preset == null) {
      _trackPresets.remove(trackId);
    } else {
      _trackPresets[trackId] = preset;
    }
  }

  Future<void> clearSoundFont() async {
    await stop();
    _trackPresets.clear();
    final bank = _soundFontBank;
    _soundFontBank = null;
    if (bank != null) await bank.dispose();
  }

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
    return absolute.clamp(arrangement.loopStartTick, arrangement.loopEndTick);
  }

  Future<void>? _initialization;
  Future<void>? _deviceStart;

  /// Initializes the engine ahead of the first musical interaction.
  ///
  /// WebAssembly initialization can take long enough to outlive the browser's
  /// transient user activation. Preparing the engine while the workspace is
  /// opening lets the first fretboard/play tap start the output device directly
  /// from the user gesture instead of awaiting WASM initialization first.
  Future<void> prepare() {
    final pending = _initialization;
    if (pending != null) return pending;

    final engine = _engine;
    if (engine.isInitialized) {
      _configureEngine(engine);
      return Future<void>.value();
    }

    final initialization = _initializeEngine(engine);
    _initialization = initialization;
    return initialization.whenComplete(() {
      if (identical(_initialization, initialization)) {
        _initialization = null;
      }
    });
  }

  Future<void> _initializeEngine(SoLoud engine) async {
    _logAudio(
      'initializing SoLoud; web=$kIsWeb; '
      'alreadyInitialized=${engine.isInitialized}',
    );
    try {
      engine.setAudioDeviceIdleTimeout(const Duration(seconds: 10));
      if (!engine.isInitialized) {
        await engine.init(bufferSize: 2048, lowLatency: true);
      }
      _configureEngine(engine);
      _logAudio('SoLoud initialized successfully');
    } catch (error, stackTrace) {
      _logAudio('SoLoud initialization failed: $error\n$stackTrace');
      rethrow;
    }
  }

  void _configureEngine(SoLoud engine) {
    // Keep the device alive while sources are prepared. The default idle
    // timeout is only 500 ms; loading the first WebAudio/WASM sources can
    // exceed it, leaving the device stopped before the first voice is sent.
    engine.setAudioDeviceIdleTimeout(const Duration(seconds: 10));
    engine.setMaxActiveVoiceCount(256);
    engine.setGlobalVolume(_masterVolume);
  }

  /// Starts the output device. When [prepare] has completed, this method
  /// reaches startAudioDevice synchronously before its first await, preserving
  /// the browser's user-activation window for the initiating tap.
  Future<void> _ensureInitialized() async {
    final engine = _engine;
    final pending = _initialization;
    if (pending != null) {
      await pending;
    } else if (!engine.isInitialized) {
      await prepare();
    }
    _configureEngine(engine);
    await _startAudioDeviceIfNeeded(engine);
    _ensureTrackBuses();
  }

  Future<void> _startAudioDeviceIfNeeded(SoLoud engine) async {
    if (engine.getAudioDeviceState() == AudioDeviceState.started) return;
    final pending = _deviceStart;
    if (pending != null) {
      await pending;
      return;
    }
    final starting = engine.startAudioDevice();
    _deviceStart = starting;
    try {
      await starting;
    } finally {
      if (identical(_deviceStart, starting)) _deviceStart = null;
    }
  }

  void _ensureTrackBuses() {
    for (final id in const ['percussion', 'bass', 'harmony', 'melody']) {
      final bus = _trackBuses.putIfAbsent(
        id,
        () => _engine.createMixingBus(name: 'luma_$id'),
      );
      if (!bus.isActive) bus.playOnEngine();
      _trackVolumes.putIfAbsent(id, () => 1);
      _trackAudible.putIfAbsent(id, () => true);
    }
    final fretboardBus = _fretboardBus ??= _engine.createMixingBus(
      name: 'luma_fretboard',
    );
    if (!fretboardBus.isActive) fretboardBus.playOnEngine();
  }

  void _setTrackBusVolume(String trackId) {
    final bus = _trackBuses[trackId];
    final handle = bus?.soundHandle;
    if (bus == null ||
        handle == null ||
        !bus.isActive ||
        !_engine.isInitialized) {
      return;
    }
    final target = (_trackAudible[trackId] ?? true)
        ? (_trackVolumes[trackId] ?? 1)
        : 0.0;
    try {
      _engine.fadeVolume(handle, target, const Duration(milliseconds: 35));
    } catch (_) {
      // The bus may be between engine shutdown and disposal.
    }
    final trackHandles = _soundFontHandlesByTrack[trackId];
    if (trackHandles == null || trackHandles.isEmpty) return;
    for (final handle in trackHandles) {
      final gain = _soundFontVoiceGains[handle];
      if (gain == null) continue;
      try {
        _engine.fadeVolume(
          handle,
          gain * target,
          const Duration(milliseconds: 35),
        );
      } catch (_) {
        // SoundFont voice may have ended naturally.
      }
    }
  }

  void setTrackVolume(String trackId, double volume) {
    if (!volume.isFinite || volume < 0 || volume > 1) {
      throw ArgumentError.value(volume, 'volume');
    }
    _trackVolumes[trackId] = volume;
    _setTrackBusVolume(trackId);
  }

  void setTrackMix(List<ArrangementTrack> tracks) {
    final hasSolo = tracks.any((track) => track.solo && !track.muted);
    _activeTracks = {for (final track in tracks) track.id: track};
    for (final track in tracks) {
      _trackVolumes[track.id] = track.volume;
      _trackAudible[track.id] =
          !track.muted && (!hasSolo || track.solo);
      _setTrackBusVolume(track.id);
    }
  }

  void _applyArrangementMix(MusicArrangement arrangement) {
    setTrackMix(arrangement.tracks);
  }

  /// Exposes automatic output-device startup failures for visible diagnostics.
  Stream<String> get deviceStartFailures =>
      _engine.audioDeviceStartFailures.map((failure) => failure.toString());

  String _sourceKey(ArrangementTrack track, ArrangementNote note) =>
      track.kind == ArrangementTrackKind.percussion
      ? 'drum_${note.midi}'
      : 'pitched_${note.midi}';

  Future<List<_VoiceLayer>> _sourceFor(
    ArrangementTrack track,
    ArrangementNote note,
  ) {
    final key = _sourceKey(track, note);
    final existing = _sources[key];
    if (existing != null) return Future.value(existing);

    // Arrangement preparation and fretboard audition can request the same
    // pitch concurrently. Share one decode/load operation instead of creating
    // duplicate SoLoud sources for the same PCM data.
    final pending = _sourceLoads[key];
    if (pending != null) return pending;

    final loading = _loadSource(track, note, key);
    _sourceLoads[key] = loading;
    return loading.whenComplete(() {
      if (identical(_sourceLoads[key], loading)) {
        _sourceLoads.remove(key);
      }
    });
  }

  Future<List<_VoiceLayer>> _loadSource(
    ArrangementTrack track,
    ArrangementNote note,
    String key,
  ) async {
    late final List<_VoiceLayer> layers;
    if (track.kind == ArrangementTrackKind.percussion) {
      final duration = _drumDuration(note.midi);
      final source = await _engine.loadMem(
        'luna_$key.wav',
        _drumSample(note.midi),
        mode: LoadMode.memory,
      );
      layers = [_VoiceLayer(source, 1, duration: duration)];
    } else {
      // Bass, harmony and melody currently use the same one-note PCM render.
      // Share a single decoded source for each MIDI pitch across all tracks.
      final source = await _engine.loadMem(
        'luna_${key}.wav',
        strum(
          [note.midi],
          duration: const Duration(milliseconds: 1500),
        ),
        mode: LoadMode.memory,
      );
      layers = [_VoiceLayer(source, 1)];
    }
    // Every source loaded by this backend must be released by dispose(),
    // including percussion samples.
    _ownedSources.add(layers.first.source);
    _sources[key] = layers;
    return layers;
  }

  Future<void> _prepareSources(MusicArrangement arrangement) async {
    final audibleTracks = {
      for (final track in arrangement.tracks) track.id: track,
    };
    final needed = <String, ArrangementNote>{};
    final presets = <Preset>{};
    final bank = _soundFontBank;
    for (final note in arrangement.notes) {
      final track = audibleTracks[note.trackId];
      if (track == null || note.velocity <= 0) continue;
      final preset = _trackPresets[track.id];
      if (preset != null && bank != null) {
        presets.add(preset);
      } else {
        needed.putIfAbsent(_sourceKey(track, note), () => note);
      }
    }

    // Decode in small concurrent batches: avoid serial startup latency without
    // flooding the browser with every distinct PCM decode at once.
    const batchSize = 8;
    final entries = needed.entries.toList(growable: false);
    for (var offset = 0; offset < entries.length; offset += batchSize) {
      final batch = entries.skip(offset).take(batchSize);
      await Future.wait([
        for (final entry in batch)
          _sourceFor(
            audibleTracks[entry.value.trackId]!,
            entry.value,
          ),
      ]);
    }
    if (bank != null && presets.isNotEmpty) {
      await Future.wait(presets.map(bank.preload));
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
    // Request device startup immediately from the play-button gesture,
    // before stop() or source preparation can yield to the event loop.
    final deviceReady = _ensureInitialized();
    await stop();
    final request = ++_requestId;
    await deviceReady;
    if (request != _requestId) return;
    await _prepareSources(arrangement);
    if (request != _requestId) return;

    _arrangement = arrangement;
    _applyArrangementMix(arrangement);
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
    _scheduleNext();
  }

  // A self-rescheduling timer never queues redundant periodic callbacks while
  // a previous scheduling pass is still doing async SoundFont work.
  void _scheduleNext() {
    if (!_playing || _scheduler != null) return;
    _scheduler = Timer(_scheduleInterval, () {
      _scheduler = null;
      unawaited(_scheduleAhead().then((_) {
        if (_playing) _scheduleNext();
      }, onError: (Object error, StackTrace stackTrace) {
        _logAudio('scheduler failed: $error\n$stackTrace');
        _playing = false;
        _scheduler?.cancel();
        _scheduler = null;
      }));
    });
  }

  Future<void> _scheduleAhead() async {
    if (!_playing || _scheduling) return;
    final arrangement = _arrangement;
    if (arrangement == null) return;
    _scheduling = true;
    final requestId = _requestId;
    final completion = Completer<void>();
    _schedulingDone = completion;
    try {
      final elapsed = _engine.getEngineTime() - _baseTime;
      final currentOffset = elapsed.isNegative
          ? 0
          : _ticksForDuration(elapsed, arrangement.bpm);
      if (!_schedulingComplete) {
        final lookAheadTicks = _ticksForDuration(_lookAhead, arrangement.bpm);
        await _scheduleUntil(
          currentOffset + lookAheadTicks,
          requestId: requestId,
        );
      }
      if (requestId != _requestId || !_playing) return;
      if (!_looping &&
          !elapsed.isNegative &&
          currentOffset >= arrangement.loopEndTick - _startTick) {
        _lastPositionTick = arrangement.loopEndTick;
        _playing = false;
        _scheduler?.cancel();
        _scheduler = null;
      }
      _cleanupFinishedVoices();
    } catch (error, stackTrace) {
      _logAudio('SCHEDULER ERROR: $error\n$stackTrace');
      rethrow;
    } finally {
      _scheduling = false;
      if (identical(_schedulingDone, completion)) _schedulingDone = null;
      completion.complete();
    }
  }

  void _cleanupFinishedVoices() {
    final now = _engine.getEngineTime();
    if (_lastVoiceCleanupAt != Duration.zero &&
        now - _lastVoiceCleanupAt < _voiceCleanupInterval) {
      return;
    }
    _lastVoiceCleanupAt = now;

    bool isActive(SoundHandle handle) {
      try {
        return _engine.getIsValidVoiceHandle(handle);
      } catch (_) {
        return false;
      }
    }

    _handles.removeWhere((handle) => !isActive(handle));
    _auditionHandles.removeWhere((handle) => !isActive(handle));

    // SoundFont voices were previously retained in these maps until Stop,
    // even after SoLoud had finished them. Prune them with the same bounded
    // maintenance pass so live mixer updates do not walk dead voices forever.
    final completed = _soundFontVoiceGains.keys
        .where((handle) => !isActive(handle))
        .toList(growable: false);
    for (final handle in completed) {
      _soundFontVoiceGains.remove(handle);
      final trackId = _soundFontVoiceTracks.remove(handle);
      if (trackId != null) {
        final handles = _soundFontHandlesByTrack[trackId];
        handles?.remove(handle);
        if (handles != null && handles.isEmpty) {
          _soundFontHandlesByTrack.remove(trackId);
        }
      }
    }
  }

  Future<void> _scheduleUntil(
    int targetOffset, {
    required int requestId,
  }) async {
    final arrangement = _arrangement!;
    final audibleTracks = _activeTracks;
    final maxChunkTicks = _ticksForDuration(_scheduleChunk, arrangement.bpm);
    while (_nextOffsetTick < targetOffset &&
        !_schedulingComplete &&
        _playing &&
        requestId == _requestId) {
      final chunkStart = _nextLocalTick;
      final offsetStart = _nextOffsetTick;
      final available = arrangement.loopEndTick - chunkStart;
      final step = min(
        min(targetOffset - _nextOffsetTick, available),
        maxChunkTicks,
      );
      if (step <= 0) break;
      final chunkEnd = chunkStart + step;
      List<Future<void>>? pendingVoices;

      // Dispatch every event in this time window together. Each voice keeps
      // its own absolute engine timestamp, so chords, bass and drums overlap
      // instead of waiting for the previous instrument's async setup.
      while (_noteCursor < _orderedNotes.length &&
          _orderedNotes[_noteCursor].startTick < chunkEnd &&
          _playing &&
          requestId == _requestId) {
        final note = _orderedNotes[_noteCursor++];
        if (note.startTick < chunkStart || note.velocity <= 0) continue;
        final track = audibleTracks[note.trackId];
        if (track == null) {
          _logAudio('skipping note ${note.id}: unknown trackId=${note.trackId}');
          continue;
        }
        final noteOffset = offsetStart + note.startTick - chunkStart;
        final atTime =
            _baseTime + _durationForTicks(noteOffset, arrangement.bpm);
        final noteDuration = _durationForTicks(
          note.durationTicks,
          arrangement.bpm,
        );
        final pending = _scheduleNoteVoice(
          note: note,
          track: track,
          atTime: atTime,
          noteDuration: noteDuration,
          requestId: requestId,
        );
        if (pending != null) (pendingVoices ??= <Future<void>>[]).add(pending);
      }

      final pending = pendingVoices;
      if (pending != null && pending.isNotEmpty) {
        await Future.wait(pending);
      } else {
        // Yield between bounded procedural batches so the browser can paint
        // and process input while the engine look-ahead queue is filled.
        await Future<void>.delayed(Duration.zero);
      }
      if (!_playing || requestId != _requestId) return;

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

  /// Returns a future only when SoundFont playback or an unexpected cache
  /// miss requires asynchronous work. The normal procedural path is entirely
  /// synchronous because all its sources were prepared before transport start.
  Future<void>? _scheduleNoteVoice({
    required ArrangementNote note,
    required ArrangementTrack track,
    required Duration atTime,
    required Duration noteDuration,
    required int requestId,
  }) {
    if (!_playing || requestId != _requestId) return null;
    final preset = _trackPresets[track.id];
    final bank = _soundFontBank;
    if (preset != null && bank != null) {
      return _scheduleSoundFontNoteVoice(
        note: note,
        track: track,
        preset: preset,
        bank: bank,
        atTime: atTime,
        noteDuration: noteDuration,
        requestId: requestId,
      );
    }

    final layers = _sources[_sourceKey(track, note)];
    if (layers != null) {
      _scheduleProceduralVoice(
        note: note,
        track: track,
        layers: layers,
        atTime: atTime,
        noteDuration: noteDuration,
      );
      return null;
    }

    // This is only expected if an instrument preset/cache changes during
    // playback. Keep the fallback safe, but do not make it the common path.
    return _sourceFor(track, note).then((loaded) {
      if (!_playing || requestId != _requestId) return;
      _scheduleProceduralVoice(
        note: note,
        track: track,
        layers: loaded,
        atTime: atTime,
        noteDuration: noteDuration,
      );
    });
  }

  Future<void> _scheduleSoundFontNoteVoice({
    required ArrangementNote note,
    required ArrangementTrack track,
    required Preset preset,
    required SoundFontBank bank,
    required Duration atTime,
    required Duration noteDuration,
    required int requestId,
  }) async {
    try {
      final voice = await bank.play(
        preset: preset,
        midi: note.midi,
        velocity: (note.velocity * 127).round().clamp(1, 127).toInt(),
        volume: note.velocity * .78,
        atTime: atTime,
        duration: noteDuration,
      );
      if (!_playing || requestId != _requestId) {
        for (final handle in voice.handles) {
          try {
            _engine.stop(handle);
          } catch (_) {
            // A stale voice may already have ended.
          }
        }
        return;
      }
      if (voice.handles.isNotEmpty) {
        _handles.addAll(voice.handles);
        for (final handle in voice.handles) {
          _soundFontVoiceGains[handle] = note.velocity * .78;
          _soundFontVoiceTracks[handle] = track.id;
          _soundFontHandlesByTrack
              .putIfAbsent(track.id, () => <SoundHandle>{})
              .add(handle);
          final audible = _trackAudible[track.id] ?? true;
          final level = audible ? (_trackVolumes[track.id] ?? track.volume) : 0;
          _engine.fadeVolume(
            handle,
            note.velocity * .78 * level,
            const Duration(milliseconds: 8),
          );
        }
        return;
      }
    } catch (error, stackTrace) {
      _logAudio('SoundFont note failed; falling back to WAV: $error\n$stackTrace');
    }

    final layers =
        _sources[_sourceKey(track, note)] ?? await _sourceFor(track, note);
    if (!_playing || requestId != _requestId) return;
    _scheduleProceduralVoice(
      note: note,
      track: track,
      layers: layers,
      atTime: atTime,
      noteDuration: noteDuration,
    );
  }

  void _scheduleProceduralVoice({
    required ArrangementNote note,
    required ArrangementTrack track,
    required List<_VoiceLayer> layers,
    required Duration atTime,
    required Duration noteDuration,
  }) {
    for (final layer in layers) {
      final isPercussion = track.kind == ArrangementTrackKind.percussion;
      final sourceDuration = _engine.getLength(layer.source);
      final voiceDuration = isPercussion
          ? (layer.duration ?? sourceDuration)
          : (noteDuration < sourceDuration ? noteDuration : sourceDuration);
      final baseGain = isPercussion ? .5 : .42;
      final targetVolume = note.velocity * baseGain * layer.gain;
      final bus = _trackBuses[track.id];
      if (bus == null || !bus.isActive) {
        throw StateError('Мікшерну шину ${track.id} не ініціалізовано.');
      }
      final handle = bus.playScheduled(
        layer.source,
        atTime,
        duration: voiceDuration,
        volume: targetVolume,
        looping: false,
      );
      if (isPercussion) {
        _scheduleEnvelope(
          handle: handle,
          atTime: atTime,
          duration: voiceDuration,
          targetVolume: targetVolume,
          percussion: true,
        );
      } else if (voiceDuration < sourceDuration &&
          voiceDuration > Duration.zero) {
        final release = Duration(
          microseconds: min(18000, max(1000, voiceDuration.inMicroseconds ~/ 5)),
        );
        final fadeAt = atTime + voiceDuration - release;
        _engine.fadeScheduled(
          handle,
          fadeAt,
          0,
          release,
          thenStop: true,
        );
      }
      _handles.add(handle);
    }
  }

  void _scheduleEnvelope({
    required SoundHandle handle,
    required Duration atTime,
    required Duration duration,
    required double targetVolume,
    required bool percussion,
  }) {
    if (percussion) {
      // Drum one-shots already contain their transient and decay envelopes.
      _engine.fadeScheduled(
        handle,
        atTime,
        targetVolume,
        const Duration(milliseconds: 2),
      );
      return;
    }

    final attack = Duration(
      microseconds: min(8000, max(1000, duration.inMicroseconds ~/ 4)),
    );
    final release = Duration(
      microseconds: min(18000, max(1000, duration.inMicroseconds ~/ 3)),
    );
    final decayDuration = duration - attack - release;
    _engine.fadeScheduled(handle, atTime, targetVolume, attack);
    if (decayDuration.inMicroseconds > 0) {
      _engine.fadeScheduled(
        handle,
        atTime + attack,
        targetVolume * .3,
        decayDuration,
      );
    }
    _engine.fadeScheduled(
      handle,
      atTime + duration - release,
      0,
      release,
      thenStop: true,
    );
  }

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
    _activeTracks = {};
    final schedulingDone = _schedulingDone;
    if (schedulingDone != null) await schedulingDone.future;
    final engine = _engineInstance;
    if (engine != null &&
        engine.isInitialized &&
        (_handles.isNotEmpty || _auditionHandles.isNotEmpty)) {
      final handles = [..._handles, ..._auditionHandles];
      _handles.clear();
      _auditionHandles.clear();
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
      _auditionHandles.clear();
    }
    _soundFontVoiceGains.clear();
    _soundFontVoiceTracks.clear();
    _soundFontHandlesByTrack.clear();
    _lastVoiceCleanupAt = Duration.zero;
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

  Future<void> setFretboardAudible(bool audible) async {
    _fretboardAudible = audible;
    if (audible) return;
    _auditionRequestId++;
    final engine = _engineInstance;
    if (engine == null || !engine.isInitialized) return;
    final handles = List<SoundHandle>.of(_auditionHandles);
    _auditionHandles.clear();
    for (final handle in handles) {
      try {
        if (engine.getIsValidVoiceHandle(handle)) {
          await engine.stop(
            handle,
            fadeOut: const Duration(milliseconds: 12),
          );
        }
      } catch (_) {
        // A preview may finish naturally while the independent switch closes.
      }
    }
  }

  Future<void> auditionNote(int midi, {double volume = .75}) async {
    if (!_fretboardAudible) return;
    final auditionRequest = ++_auditionRequestId;
    await _ensureInitialized();
    if (!_fretboardAudible || auditionRequest != _auditionRequestId) return;
    // Fretboard previews are monophonic. Fade the old voice before the new
    // one begins so rapid taps do not create overlapping procedural tails.
    final engine = _engine;
    final previousAuditions = List<SoundHandle>.of(_auditionHandles);
    _auditionHandles.clear();
    final now = engine.getEngineTime();
    const handoff = Duration(milliseconds: 12);
    final attackAt = now + handoff;
    for (final handle in previousAuditions) {
      try {
        if (engine.getIsValidVoiceHandle(handle)) {
          engine.fadeScheduled(handle, now, 0, handoff, thenStop: true);
        }
      } catch (_) {
        // A preview may have ended naturally between taps.
      }
    }
    final track = const ArrangementTrack(
      id: 'melody',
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
    final bank = _soundFontBank;
    final preset = _trackPresets['melody'];
    if (bank != null && preset != null) {
      try {
        final voice = await bank.play(
          preset: preset,
          midi: midi,
          velocity: 100,
          volume: 0,
          atTime: attackAt,
          duration: const Duration(milliseconds: 650),
        );
        if (auditionRequest != _auditionRequestId || !_fretboardAudible) {
          for (final handle in voice.handles) {
            try { engine.stop(handle); } catch (_) {}
          }
          return;
        }
        if (voice.handles.isNotEmpty) {
          final gain = volume.clamp(0.0, 1.0).toDouble();
          for (final handle in voice.handles) {
            engine.fadeScheduled(
              handle,
              attackAt,
              gain,
              const Duration(milliseconds: 12),
            );
            engine.fadeScheduled(
              handle,
              attackAt + const Duration(milliseconds: 565),
              0,
              const Duration(milliseconds: 85),
              thenStop: true,
            );
          }
          _auditionHandles.addAll(voice.handles);
          return;
        }
      } catch (error, stackTrace) {
        _logAudio('SoundFont fretboard audition failed; falling back to WAV: $error\n$stackTrace');
      }
    }

    final layers = await _sourceFor(track, note);
    if (!_fretboardAudible || auditionRequest != _auditionRequestId) return;
    final bus = _fretboardBus;
    if (bus == null || !bus.isActive) {
      throw StateError('Окрему шину звуку грифа не ініціалізовано.');
    }
    for (final layer in layers) {
      final targetVolume = (volume * layer.gain).clamp(0.0, 1.0).toDouble();
      // Match Music Studio: play the already-shaped WAV directly through the
      // melody bus. strum() starts at silence and contains its own decay.
      final handle = bus.playScheduled(
        layer.source,
        attackAt,
        duration: engine.getLength(layer.source),
        volume: targetVolume,
        looping: false,
      );
      _auditionHandles.add(handle);
    }
  }

  /// Runs three short playback probes from a user gesture and logs each layer.
  /// The probes bypass the arrangement envelope to localize source decoding,
  /// bus routing, and scheduled playback independently.
  Future<void> runAudioDiagnostics() async {
    _logAudio('========== AUDIO DIAGNOSTICS START ==========');
    AudioSource? source;
    SoundHandle? directHandle;
    SoundHandle? busHandle;
    SoundHandle? scheduledHandle;
    final engine = _engine;
    final run = ++_diagnosticRun;
    double? previousBusVolume;
    try {
      await _ensureInitialized();
      _logAudio(
        'engine initialized=${engine.isInitialized}, '
        'masterVolume=$_masterVolume, '
        'activeVoices=${engine.getActiveVoiceCount()}, '
        'voiceCount=${engine.getVoiceCount()}',
      );
      source = await engine.loadMem(
        'luma_diagnostic_c4_$run.wav',
        strum([60]),
        mode: LoadMode.memory,
      );
      _logAudio(
        'probe source valid=${engine.isValidAudioSource(source)}, '
        'length=${engine.getLength(source)}',
      );

      directHandle = engine.play(source, volume: .8, looping: false);
      final directValid = !directHandle.isError &&
          engine.getIsValidVoiceHandle(directHandle);
      _logAudio(
        'DIRECT play: handle=${directHandle.id}, '
        'error=${directHandle.isError}, valid=$directValid, '
        'volume=${directValid ? engine.getVolume(directHandle) : 'n/a'}',
      );
      // strum() produces a two-second WAV. Let each immediate probe finish
      // before starting the next one, otherwise identical notes overlap and
      // make the routing/scheduling comparison misleading.
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      if (engine.getIsValidVoiceHandle(directHandle)) {
        await engine.stop(
          directHandle,
          fadeOut: const Duration(milliseconds: 10),
        );
      }
      _logAudio(
        'DIRECT probe finished; activeVoices=${engine.getActiveVoiceCount()}',
      );

      final activeBus = _trackBuses['melody'];
      if (activeBus == null || !activeBus.isActive) {
        throw StateError('Melody bus is missing or inactive during diagnostics.');
      }
      final busMaster = activeBus.soundHandle;
      if (busMaster != null && engine.getIsValidVoiceHandle(busMaster)) {
        previousBusVolume = engine.getVolume(busMaster);
        engine.setVolume(busMaster, 1);
      }
      busHandle = activeBus.play(source, volume: .8, looping: false);
      final busVoiceValid = !busHandle.isError &&
          engine.getIsValidVoiceHandle(busHandle);
      _logAudio(
        'BUS play: busActive=${activeBus.isActive}, '
        'busHandle=${busMaster?.id}, busVolumeBefore=$previousBusVolume, '
        'voice=${busHandle.id}, error=${busHandle.isError}, '
        'valid=$busVoiceValid, '
        'voiceVolume=${busVoiceValid ? engine.getVolume(busHandle) : 'n/a'}',
      );
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      if (engine.getIsValidVoiceHandle(busHandle)) {
        await engine.stop(
          busHandle,
          fadeOut: const Duration(milliseconds: 10),
        );
      }
      _logAudio(
        'BUS probe finished; activeVoices=${engine.getActiveVoiceCount()}',
      );

      final scheduledAt =
          engine.getEngineTime() + const Duration(milliseconds: 250);
      scheduledHandle = activeBus.playScheduled(
        source,
        scheduledAt,
        duration: engine.getLength(source),
        volume: .8,
        looping: false,
      );
      final scheduledValid = !scheduledHandle.isError &&
          engine.getIsValidVoiceHandle(scheduledHandle);
      _logAudio(
        'SCHEDULED play: at=$scheduledAt, voice=${scheduledHandle.id}, '
        'error=${scheduledHandle.isError}, valid=$scheduledValid, '
        'volume=${scheduledValid ? engine.getVolume(scheduledHandle) : 'n/a'}',
      );
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      _logAudio(
        'SCHEDULED probe finished; '
        'valid=${engine.getIsValidVoiceHandle(scheduledHandle)}, '
        'activeVoices=${engine.getActiveVoiceCount()}',
      );
    } catch (error, stackTrace) {
      _logAudio('DIAGNOSTIC FAILED: $error\n$stackTrace');
      rethrow;
    } finally {
      if (previousBusVolume != null) {
        final busMaster = _trackBuses['melody']?.soundHandle;
        if (busMaster != null && engine.getIsValidVoiceHandle(busMaster)) {
          engine.setVolume(busMaster, previousBusVolume);
        }
      }
      for (final handle in [directHandle, busHandle, scheduledHandle]) {
        if (handle != null && engine.isInitialized) {
          try {
            if (engine.getIsValidVoiceHandle(handle)) {
              await engine.stop(
                handle,
                fadeOut: const Duration(milliseconds: 10),
              );
            }
          } catch (error) {
            _logAudio('probe cleanup warning: $error');
          }
        }
      }
      if (source != null && engine.isInitialized) {
        try {
          await engine.disposeSource(source);
        } catch (error) {
          _logAudio('source cleanup warning: $error');
        }
      }
      _logAudio('========== AUDIO DIAGNOSTICS END ==========');
    }
  }
  Future<void> dispose() async {
    await stop();
    final bank = _soundFontBank;
    _soundFontBank = null;
    if (bank != null) await bank.dispose();

    final engine = _engineInstance;
    if (engine != null && engine.isInitialized) {
      for (final source in _ownedSources) {
        try {
          await engine.disposeSource(source);
        } catch (_) {
          // The engine may already have reclaimed a source.
        }
      }
    }
    _sources.clear();
    _sourceLoads.clear();
    _ownedSources.clear();
    _soundFontVoiceGains.clear();
    _soundFontVoiceTracks.clear();
    _soundFontHandlesByTrack.clear();
    _auditionRequestId++;
    _deviceStart = null;
    for (final bus in _trackBuses.values.toList()) {
      try {
        await bus.dispose(fadeOut: const Duration(milliseconds: 25));
      } catch (_) {
        // Engine shutdown may already have invalidated the bus.
      }
    }
    _trackBuses.clear();
    final fretboardBus = _fretboardBus;
    _fretboardBus = null;
    if (fretboardBus != null) {
      try {
        await fretboardBus.dispose(fadeOut: const Duration(milliseconds: 25));
      } catch (_) {
        // Engine shutdown may already have invalidated the fretboard bus.
      }
    }
    _trackVolumes.clear();
    _trackAudible.clear();
  }

  static int _ticksForDuration(Duration duration, int bpm) =>
      duration.inMicroseconds *
      bpm *
      defaultTicksPerQuarter ~/
      (60 * Duration.microsecondsPerSecond);

  static Duration _durationForTicks(int ticks, int bpm) => Duration(
    microseconds:
        (ticks *
                60 *
                Duration.microsecondsPerSecond /
                (bpm * defaultTicksPerQuarter))
            .round(),
  );


  static Duration _drumDuration(int midi) => switch (midi) {
    36 => const Duration(milliseconds: 240),
    38 => const Duration(milliseconds: 190),
    42 => const Duration(milliseconds: 55),
    45 => const Duration(milliseconds: 210),
    46 => const Duration(milliseconds: 240),
    47 => const Duration(milliseconds: 180),
    49 => const Duration(milliseconds: 680),
    _ => const Duration(milliseconds: 100),
  };

  /// Deterministic synthesized drum voices with distinct transient/envelope
  /// profiles. MIDI note numbers follow the General MIDI percussion map.
  static Uint8List _drumSample(int midi) {
    const sampleRate = 22050;
    final duration = _drumDuration(midi);
    final frames =
        (sampleRate * duration.inMicroseconds / Duration.microsecondsPerSecond)
            .round();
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
      final progress = i / frames;
      final noise = _noise(i);
      final wave = switch (midi) {
        // Kick: short click plus a fast downward pitch sweep and sub body.
        36 =>
          (sin(2 * pi * (48 * t + 75 * (1 - exp(-30 * t)) / 30)) *
                  exp(-13 * t) *
                  .9) +
              noise * exp(-95 * t) * .16,
        // Snare: noisy wires over a tuned low-mid shell.
        38 =>
          (noise * .68 * exp(-19 * t)) +
              (sin(2 * pi * 185 * t) * .28 * exp(-24 * t)) +
              (sin(2 * pi * 330 * t) * .12 * exp(-32 * t)),
        // Closed and open hats: metallic inharmonic partials plus noise.
        42 || 46 =>
          (noise * .62 +
                  sin(2 * pi * 7130 * t) * .2 +
                  sin(2 * pi * 9310 * t) * .12 +
                  sin(2 * pi * 11700 * t) * .08) *
              exp(-(midi == 42 ? 82 : 13) * t),
        // Low/mid toms.
        45 || 47 =>
          (sin(2 * pi * (midi == 45 ? 92 : 132) * t) * .72 + noise * .18) *
              exp(-15 * t),
        // Crash: bright noisy wash with a long, soft decay.
        49 =>
          (noise * .72 +
                  sin(2 * pi * 6100 * t) * .12 +
                  sin(2 * pi * 8700 * t) * .1 +
                  sin(2 * pi * 10300 * t) * .08) *
              exp(-5.8 * t),
        _ => noise * exp(-28 * t),
      };
      final attack = min(1.0, t / (midi == 49 ? .012 : .002)).toDouble();
      final release = switch (midi) {
        49 => pow(max(0.0, 1 - progress), .65).toDouble(),
        42 => pow(max(0.0, 1 - progress), 1.4).toDouble(),
        _ => pow(max(0.0, 1 - progress), 1.8).toDouble(),
      };
      final sample = (wave * attack * release * .78 * 30000)
          .round()
          .clamp(-32768, 32767)
          .toInt();
      data.setInt16(44 + i * 2, sample, Endian.little);
    }
    return bytes;
  }

  static double _noise(int index) {
    final value = sin((index + 1) * 12.9898) * 43758.5453;
    return (value - value.floor()) * 2 - 1;
  }
}
