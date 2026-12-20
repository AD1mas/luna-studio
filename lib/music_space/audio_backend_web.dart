@JS()
library;
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show debugPrint;
import 'arrangement.dart';
import 'midi_export.dart';
import 'soundfont_bank.dart';

@JS('LumaSpessaReady')
external JSPromise<JSAny?> get _bridgeReady;
@JS('LumaSpessa.invoke')
external JSPromise<JSString> _invoke(JSString action, JSString payload);
@JS('LumaSpessa.state')
external JSString _readState();

/// Flutter-facing adapter. Sequencer owns every musical event and its timing.
class ArrangementAudioBackend {
  static const _defaultSoundFontUrl = 'assets/soundfonts/generaluser-gs-2.0.3.sf2';
  final StreamController<String> _deviceFailures = StreamController<String>.broadcast();
  final List<String> _diagnostics = [];
  final Map<String, Preset> _trackPresets = {};
  final Map<String, int> _trackChannels = {};
  final Map<String, double> _trackVolumes = {};
  final Map<String, bool> _trackAudible = {};
  int _presetRevision = 0;
  int _loadedPresetRevision = -1;
  bool _looping = true;
  Future<void>? _preparing;
  Future<void>? _defaultBankLoading;
  MusicArrangement? _arrangement;
  SoundFontBank? _defaultBank;
  SoundFontBank? _customBank;
  SoundFontBank? _soundFontBank;
  int _lastPositionTick = 0;
  bool _fretboardAudible = true;
  int _auditionRequest = 0;
  bool _disposed = false;

  String get diagnosticReport => _diagnostics.join('\n');
  Stream<String> get deviceStartFailures => _deviceFailures.stream;
  SoundFontBank? get soundFontBank => _soundFontBank;
  bool get isPlaying => _safeState()['playing'] == true;

  int get positionTick {
    final arrangement = _arrangement;
    if (arrangement == null) return _lastPositionTick;
    final state = _safeState();
    final seconds = (state['currentTime'] as num?)?.toDouble() ?? 0;
    final rawTicks = (seconds * arrangement.bpm * arrangement.ticksPerQuarter / 60).round();
    final length = arrangement.loopEndTick - arrangement.loopStartTick;
    if (length <= 0) return arrangement.loopStartTick;
    if (state['playing'] == true && state['looping'] == true) {
      return arrangement.loopStartTick + rawTicks % length;
    }
    return (arrangement.loopStartTick + rawTicks)
        .clamp(arrangement.loopStartTick, arrangement.loopEndTick)
        .toInt();
  }

  Preset? presetForTrack(String trackId) => _trackPresets[trackId];

  void _log(String message) {
    final line = '${DateTime.now().toIso8601String()} $message';
    _diagnostics.add(line);
    if (_diagnostics.length > 240) _diagnostics.removeRange(0, _diagnostics.length - 240);
    debugPrint('[LumaAudio/SpessaSynth] $line');
  }

  Map<String, dynamic> _safeState() {
    try {
      final decoded = jsonDecode(_readState().toDart);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (error) {
      _log('State snapshot unavailable: $error');
    }
    return const {};
  }

  Future<Map<String, dynamic>> _call(String action, [Map<String, Object?> arguments = const {}]) async {
    if (_disposed && action != 'destroy') throw StateError('Audio backend has already been disposed.');
    await _bridgeReady.toDart;
    final response = await _invoke(action.toJS, jsonEncode(arguments).toJS).toDart;
    final decoded = jsonDecode(response.toDart);
    if (decoded is! Map<String, dynamic>) throw StateError('Invalid SpessaSynth bridge response for "$action".');
    if (decoded['ok'] != true) {
      final message = decoded['error']?.toString() ?? 'Unknown bridge error';
      _log('$action failed: $message');
      throw StateError(message);
    }
    return decoded;
  }

  Future<void> prepare() {
    final pending = _preparing;
    if (pending != null) return pending;
    final preparing = _prepareEngine();
    _preparing = preparing;
    return preparing;
  }

  Future<void> _prepareEngine() async {
    try {
      await _call('prepare');
      _log('AudioWorklet synthesizer ready; default SoundFont remains lazy.');
    } catch (error, stackTrace) {
      _preparing = null;
      _log('Audio initialization failed: $error\n$stackTrace');
      if (!_deviceFailures.isClosed) _deviceFailures.add(error.toString());
      rethrow;
    }
  }

  Future<SoundFontBank> _ensureDefaultSoundFont() async {
    if (_defaultBank != null) return _defaultBank!;
    final pending = _defaultBankLoading;
    if (pending != null) {
      await pending;
      return _defaultBank!;
    }
    final loading = () async {
      await prepare();
      final result = await _call('loadDefaultSoundFont', {'url': _defaultSoundFontUrl});
      final bank = _bankFromResponse(result, fallbackName: 'GeneralUser GS 2.0.3', isBuiltIn: true);
      _defaultBank = bank;
      _soundFontBank = _customBank ?? bank;
      _log('Default SoundFont loaded: ${bank.name}; presets=${bank.presets.length}.');
    }();
    _defaultBankLoading = loading;
    try {
      await loading;
    } finally {
      if (identical(_defaultBankLoading, loading)) _defaultBankLoading = null;
    }
    return _defaultBank!;
  }

  SoundFontBank _bankFromResponse(Map<String, dynamic> response, {required String fallbackName, required bool isBuiltIn}) {
    final presets = <Preset>[];
    final raw = response['presets'];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        presets.add(Preset(
          name: item['name']?.toString() ?? 'Instrument',
          program: (item['program'] as num?)?.toInt() ?? 0,
          bankMSB: (item['bankMSB'] as num?)?.toInt() ?? 0,
          bankLSB: (item['bankLSB'] as num?)?.toInt() ?? 0,
          isDrum: item['isDrum'] == true,
        ));
      }
    }
    if (presets.isEmpty) throw FormatException('SoundFont "$fallbackName" has no readable presets.');
    return SoundFontBank(name: response['name']?.toString() ?? fallbackName, presets: presets, isBuiltIn: isBuiltIn);
  }

  Future<void> start(MusicArrangement arrangement, {bool looping = true, int? fromTick, double masterVolume = 1}) async {
    if (!arrangement.isValid) throw ArgumentError('Некоректне аранжування.');
    if (!arrangement.notes.any((note) => note.velocity > 0)) {
      throw StateError('В аранжуванні поки немає чутних нот для відтворення.');
    }
    if (!masterVolume.isFinite || masterVolume < 0 || masterVolume > 1) throw ArgumentError.value(masterVolume, 'masterVolume');
    final requestedTick = fromTick ?? arrangement.loopStartTick;
    final state = _safeState();
    final canResumeLoadedSequence =
        identical(_arrangement, arrangement) &&
        state['paused'] == true &&
        state['songFinished'] != true &&
        ((state['duration'] as num?)?.toDouble() ?? 0) > 0 &&
        _looping == looping &&
        _loadedPresetRevision == _presetRevision &&
        requestedTick == _lastPositionTick;
    if (canResumeLoadedSequence) {
      await _call('resume');
      await _call('setMasterVolume', {'volume': masterVolume});
      await _pushTrackMix();
      await _call('play');
      _log('Playback resumed from tick $_lastPositionTick without reloading MIDI or SoundFont.');
      return;
    }

    await prepare();
    // Invoke resume immediately from the play gesture, before the SF2 fetch.
    final resume = _call('resume');
    await _ensureDefaultSoundFont();
    final channels = ArrangementMidiCodec.channelMap(arrangement);
    final midi = ArrangementMidiCodec.encode(arrangement, presets: _trackPresets);
    final startTick = (fromTick ?? arrangement.loopStartTick)
        .clamp(arrangement.loopStartTick, arrangement.loopEndTick - 1)
        .toInt();
    final startSeconds = (startTick - arrangement.loopStartTick) * 60 / (arrangement.bpm * arrangement.ticksPerQuarter);
    await _call('loadMidi', {'midiBase64': base64Encode(midi), 'looping': looping, 'startSeconds': startSeconds});
    await resume;
    _arrangement = arrangement;
    _looping = looping;
    _loadedPresetRevision = _presetRevision;
    _trackChannels..clear()..addAll(channels);
    _applyTrackState(arrangement.tracks);
    await _pushTrackMix();
    await _call('setMasterVolume', {'volume': masterVolume});
    await _call('play');
    _lastPositionTick = startTick;
    _log('Playback started: arrangement=${arrangement.id}, tracks=${arrangement.tracks.length}, notes=${arrangement.notes.length}, channels=${channels.length}, loop=$looping, fromTick=$startTick.');
  }

  void _applyTrackState(List<ArrangementTrack> tracks) {
    final hasSolo = tracks.any((track) => track.solo && !track.muted);
    for (final track in tracks) {
      _trackVolumes[track.id] = track.volume;
      _trackAudible[track.id] = !track.muted && (!hasSolo || track.solo);
    }
  }

  Future<void> _pushTrackMix() async {
    final channels = <Map<String, Object?>>[];
    for (final entry in _trackChannels.entries) {
      channels.add({
        'channel': entry.value,
        'volume': (_trackAudible[entry.key] ?? true) ? ((_trackVolumes[entry.key] ?? 1) * 127).round().clamp(0, 127) : 0,
        'pan': 64,
      });
    }
    await _call('setTrackMix', {'channels': channels});
  }

  void setTrackMix(List<ArrangementTrack> tracks) {
    _applyTrackState(tracks);
    unawaited(_pushTrackMix().catchError((Object error) {
      _log('Track mix update failed: $error');
    }));
  }

  void setTrackVolume(String trackId, double volume) {
    if (!volume.isFinite || volume < 0 || volume > 1) throw ArgumentError.value(volume, 'volume');
    _trackVolumes[trackId] = volume;
    unawaited(_pushTrackMix().catchError((Object error) {
      _log('Track volume update failed for "$trackId": $error');
    }));
  }

  Future<int> pause() async {
    final result = await _call('pause');
    final seconds = (result['currentTime'] as num?)?.toDouble() ?? 0;
    final arrangement = _arrangement;
    if (arrangement != null) {
      _lastPositionTick = arrangement.loopStartTick + (seconds * arrangement.bpm * arrangement.ticksPerQuarter / 60).round();
    }
    return _lastPositionTick;
  }

  Future<void> stop() async {
    if (_disposed) return;
    await _call('stop');
    _lastPositionTick = _arrangement?.loopStartTick ?? 0;
  }

  Future<void> setMasterVolume(double volume) async {
    if (!volume.isFinite || volume < 0 || volume > 1) throw ArgumentError.value(volume, 'volume');
    if (_preparing != null) await _call('setMasterVolume', {'volume': volume});
  }

  Future<void> setFretboardAudible(bool audible) async {
    _fretboardAudible = audible;
    if (!audible) {
      _auditionRequest++;
      await _call('stopAudition');
    }
  }

  Future<void> auditionNote(int midi, {double volume = .75}) async {
    if (!_fretboardAudible) return;
    if (midi < 0 || midi > 127) throw RangeError.range(midi, 0, 127, 'midi');
    final request = ++_auditionRequest;
    await prepare();
    await _ensureDefaultSoundFont();
    if (!_fretboardAudible || request != _auditionRequest) return;
    final preset = _trackPresets['melody'];
    await _call('audition', {
      'midi': midi,
      'volume': volume.clamp(0.0, 1.0),
      'program': preset?.program ?? 48,
      'bankMSB': preset?.bankMSB ?? 0,
      'bankLSB': preset?.bankLSB ?? 0,
    });
  }

  Future<SoundFontBank> loadSoundFont(Uint8List bytes) async {
    if (bytes.isEmpty) throw ArgumentError('SoundFont file is empty.');
    await prepare();
    await _ensureDefaultSoundFont();
    await stop();
    final response = await _call('loadCustomSoundFont', {'bytesBase64': base64Encode(bytes)});
    final bank = _bankFromResponse(response, fallbackName: 'Custom SoundFont', isBuiltIn: false);
    _customBank = bank;
    _soundFontBank = bank;
    _trackPresets.clear();
    _presetRevision++;
    _log('Custom SoundFont loaded: ${bank.name}; presets=${bank.presets.length}.');
    return bank;
  }

  void setTrackPreset(String trackId, Preset? preset) {
    if (preset == null) {
      _trackPresets.remove(trackId);
    } else {
      _trackPresets[trackId] = preset;
    }
    _presetRevision++;
  }

  Future<void> clearSoundFont() async {
    await stop();
    if (_customBank != null) {
      await _call('clearCustomSoundFont');
      _customBank = null;
    }
    _trackPresets.clear();
    _presetRevision++;
    _soundFontBank = _defaultBank;
    _log('Custom SoundFont cleared; built-in GeneralUser GS remains available.');
  }

  Future<void> runAudioDiagnostics() async {
    await prepare();
    await _ensureDefaultSoundFont();
    final response = await _call('diagnostics');
    _log('========== SPESSASYNTH DIAGNOSTICS ==========');
    final state = response['state'];
    if (state is Map) {
      for (final entry in state.entries) {
        _log('${entry.key}: ${entry.value}');
      }
    }
    final events = response['events'];
    if (events is List) {
      for (final event in events) {
        _log('event: $event');
      }
    }
    _log('============================================');
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      try {
        await _preparing;
      } catch (error) {
        _log('Initialization ended during dispose: $error');
      }
      try {
        await _defaultBankLoading;
      } catch (error) {
        _log('SoundFont loading ended during dispose: $error');
      }
      await _call('destroy');
    } catch (error, stackTrace) {
      _log('Dispose encountered an error: $error\n$stackTrace');
    } finally {
      if (!_deviceFailures.isClosed) await _deviceFailures.close();
    }
  }
}
