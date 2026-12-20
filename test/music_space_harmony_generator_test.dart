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
    test('procedural progressions are deterministic and seed-sensitive', () {
      const key = KeyContext(root: 9, scale: MusicalScale.naturalMinor);
      final first = HarmonyProgressionGenerator.generateProcedural(
        key: key, seed: 12, length: 8,
      );
      final repeated = HarmonyProgressionGenerator.generateProcedural(
        key: key, seed: 12, length: 8,
      );
      final variation = HarmonyProgressionGenerator.generateProcedural(
        key: key, seed: 13, length: 8,
      );
      expect(first.map((c) => c.label).toList(),
          repeated.map((c) => c.label).toList());
      expect(first.map((c) => c.label).toList(),
          isNot(variation.map((c) => c.label).toList()));
      expect(first, hasLength(8));
    });

    test('procedural progressions end on tonic with a functional cadence', () {
      for (final key in [
        const KeyContext(root: 0, scale: MusicalScale.major),
        const KeyContext(root: 9, scale: MusicalScale.naturalMinor),
      ]) {
        for (var seed = 0; seed < 64; seed++) {
          final chords = HarmonyProgressionGenerator.generateProcedural(
            key: key,
            seed: seed,
            length: 8,
          );
          expect(chords.last.root, key.root);
          final penultimate = chords[chords.length - 2].root;
          final allowedCadenceRoots = key.mode == MusicalMode.minor
              ? {
                  (key.root + 7) % 12,
                  (key.root + 10) % 12,
                  (key.root + 5) % 12,
                }
              : {
                  (key.root + 7) % 12,
                  (key.root + 11) % 12,
                };
          expect(allowedCadenceRoots, contains(penultimate));
          for (var index = 1; index < chords.length; index++) {
            expect(chords[index].label, isNot(chords[index - 1].label));
          }
        }
      }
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
