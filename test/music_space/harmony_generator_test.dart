import 'package:flutter_test/flutter_test.dart';

import '../../lib/music/music.dart';
import '../../lib/music_space/harmony_generator.dart';
import '../../lib/music_space/song_project.dart';

void main() {
  group('HarmonyProgressionGenerator', () {
    test('uses a major dominant in natural minor', () {
      const key = KeyContext(
        root: 9,
        scale: MusicalScale.naturalMinor,
      );
      const template = HarmonyProgressionTemplate(
        id: 'minor_tonic_dominant',
        name: 'i–V',
        degrees: [1, 5],
      );

      final chords = HarmonyProgressionGenerator.generate(
        key: key,
        template: template,
      );

      expect(chords.map((chord) => chord.label), ['Am', 'E']);
      expect(chords.last.kind, '');
    });

    test('starts on the tonic in approximately 85 percent of cases', () {
      const key = KeyContext(
        root: 9,
        scale: MusicalScale.naturalMinor,
      );
      var tonicStarts = 0;
      const samples = 1000;

      for (var seed = 0; seed < samples; seed++) {
        final chords = HarmonyProgressionGenerator.generateProcedural(
          key: key,
          seed: seed,
          length: 4,
        );
        if (chords.first.root == key.root) tonicStarts++;
      }

      expect(tonicStarts, inInclusiveRange(800, 900));
    });

    test('procedural minor progressions use a major V chord', () {
      const key = KeyContext(
        root: 9,
        scale: MusicalScale.naturalMinor,
      );

      var sawDominant = false;
      for (var seed = 0; seed < 256; seed++) {
        final chords = HarmonyProgressionGenerator.generateProcedural(
          key: key,
          seed: seed,
          length: 4,
        );
        for (final chord in chords) {
          if (chord.root == 4) {
            sawDominant = true;
            expect(chord.kind, '');
          }
        }
      }
      expect(sawDominant, isTrue);
    });

    test('does not replace the dominant in other minor modes', () {
      const key = KeyContext(
        root: 9,
        scale: MusicalScale.dorian,
      );
      const template = HarmonyProgressionTemplate(
        id: 'dorian_fifth',
        name: 'v',
        degrees: [5],
      );

      final chords = HarmonyProgressionGenerator.generate(
        key: key,
        template: template,
      );

      expect(chords.single.label, 'Em');
    });
  });
}
