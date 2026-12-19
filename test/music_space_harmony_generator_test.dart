import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/music.dart';
import 'package:luna_studio/music_space/harmony_generator.dart';
import 'package:luna_studio/music_space/song_project.dart';

void main() {
  group('HarmonyProgressionGenerator', () {
    test('resolves the same progression in C major and G major', () {
      final template = HarmonyProgressionCatalog.pop;
      final cMajor = HarmonyProgressionGenerator.generate(
        key: const KeyContext(root: 0, scale: MusicalScale.major),
        template: template,
      );
      final gMajor = HarmonyProgressionGenerator.generate(
        key: const KeyContext(root: 7, scale: MusicalScale.major),
        template: template,
      );
      expect(cMajor.map((chord) => chord.label), ['C', 'G', 'Am', 'F']);
      expect(gMajor.map((chord) => chord.label), ['G', 'D', 'Em', 'C']);
    });
    test('uses the selected natural minor key as tonal source of truth', () {
      final chords = HarmonyProgressionGenerator.generate(
        key: const KeyContext(root: 9, scale: MusicalScale.naturalMinor),
        template: HarmonyProgressionCatalog.minor,
      );
      expect(chords.map((chord) => chord.label), ['Am', 'F', 'C', 'G']);
    });
    test('validates templates and scale compatibility', () {
      expect(HarmonyProgressionCatalog.all, hasLength(4));
      expect(
        const HarmonyProgressionTemplate(
          id: 'invalid',
          name: 'Invalid',
          degrees: [1, 8],
        ).isValid,
        isFalse,
      );
      expect(
        () => HarmonyProgressionGenerator.generate(
          key: const KeyContext(root: 0, scale: MusicalScale.majorPentatonic),
          template: HarmonyProgressionCatalog.pop,
        ),
        throwsArgumentError,
      );
    });
  });
}
