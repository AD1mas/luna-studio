/// Sound-bank metadata shared by the Web audio adapter and the UI.
class Preset {
  final String name;
  final int program;
  final int bankMSB;
  final int bankLSB;
  final bool isDrum;
  const Preset({required this.name, required this.program, this.bankMSB = 0, this.bankLSB = 0, this.isDrum = false});
  String get label => '$name · $program';
}
class SoundFontBank {
  final String name;
  final List<Preset> presets;
  final bool isBuiltIn;
  SoundFontBank({required this.name, required List<Preset> presets, this.isBuiltIn = false})
      : presets = List.unmodifiable(presets);
}
