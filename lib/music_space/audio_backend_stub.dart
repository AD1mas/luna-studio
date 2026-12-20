import 'dart:async';
import 'dart:typed_data';
import 'arrangement.dart';
import 'soundfont_bank.dart';

/// Non-Web placeholder. The supported live synthesis target is Flutter Web.
class ArrangementAudioBackend {
  bool get isPlaying => false;
  int get positionTick => 0;
  SoundFontBank? get soundFontBank => null;
  String get diagnosticReport => 'SpessaSynth playback is available on Web only.';
  Stream<String> get deviceStartFailures => const Stream<String>.empty();
  Preset? presetForTrack(String trackId) => null;
  Future<void> prepare() async {}
  Future<void> start(MusicArrangement arrangement, {bool looping = true, int? fromTick, double masterVolume = 1}) =>
      Future<void>.error(UnsupportedError('Live audio playback is currently supported on Web only.'));
  Future<int> pause() async => 0;
  Future<void> stop() async {}
  void setTrackMix(List<ArrangementTrack> tracks) {}
  void setTrackVolume(String trackId, double volume) {}
  Future<void> setMasterVolume(double volume) async {}
  Future<void> setFretboardAudible(bool audible) async {}
  Future<void> auditionNote(int midi, {double volume = .75}) async {}
  Future<void> runAudioDiagnostics() async {}
  Future<SoundFontBank> loadSoundFont(Uint8List bytes) => Future<SoundFontBank>.error(
    UnsupportedError('SoundFont loading is currently supported on Web only.'));
  void setTrackPreset(String trackId, Preset? preset) {}
  Future<void> clearSoundFont() async {}
  Future<void> dispose() async {}
}
