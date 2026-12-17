import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:soundfont_kit/soundfont_kit.dart';

/// Owns one parsed SoundFont and its cached SoLoud playback player.
///
/// Parsing is kept separate from transport scheduling so the event engine can
/// continue using the procedural renderer whenever a preset is unavailable.
class SoundFontBank {
  final SoundFontFile file;
  final SoundFontPlayer player;

  SoundFontBank._(this.file, this.player);

  String get name {
    final value = file.name?.trim();
    if (value == null || value.isEmpty) return 'SoundFont';
    return value;
  }

  List<Preset> get presets => file.presets;

  static Future<SoundFontBank> load(Uint8List bytes) async {
    if (!SoLoud.instance.isInitialized) {
      await SoLoud.instance.init(
        bufferSize: 512,
        lowLatency: true,
      );
    }

    final file = await SoundFontFile.fromBytes(bytes);
    if (file.presets.isEmpty) {
      throw const FormatException(
        'У SoundFont не знайдено жодного пресета.',
      );
    }

    final player = file.createPlayer(
      options: const SoundFontPlayerOptions(
        joinStereoChannels: true,
        cacheAudioSources: true,
        useScheduledPlayback: true,
        defaultReleaseDuration: Duration(milliseconds: 250),
      ),
    );
    return SoundFontBank._(file, player);
  }

  Future<void> preload(Preset preset) async {
    await player.preloadPreset(preset);
  }

  Future<SoundFontVoice> play({
    required Preset preset,
    required int midi,
    required int velocity,
    required double volume,
    Duration? atTime,
    Duration? duration,
  }) async {
    return player.playPreset(
      preset,
      key: midi,
      velocity: velocity.clamp(1, 127).toInt(),
      customVolume: volume.clamp(0.0, 1.0).toDouble(),
      atTime: atTime,
      duration: duration,
      trackVoice: false,
    );
  }

  Future<void> dispose() async {
    await player.dispose();
  }
}
