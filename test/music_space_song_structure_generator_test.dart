import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music_space/song_project.dart';
import 'package:luna_studio/music_space/song_structure_generator.dart';

void main() {
  group('SongStructureGenerator', () {
    test(
      'creates a coherent complete form with harmony and section profiles',
      () {
        final sections = SongStructureGenerator.generate(
          chords: ['Am', 'F', 'C', 'G'],
          seed: 1,
        );

        expect(sections.first.role, SongSectionRole.intro);
        expect(
          sections.any((section) => section.role == SongSectionRole.verse),
          isTrue,
        );
        expect(
          sections.any((section) => section.role == SongSectionRole.chorus),
          isTrue,
        );
        expect(
          sections.any((section) => section.role == SongSectionRole.bridge),
          isTrue,
        );
        expect(sections.last.role, SongSectionRole.outro);
        expect(
          sections.every((section) => section.segments.isNotEmpty),
          isTrue,
        );
        expect(
          sections
              .expand((section) => section.segments)
              .every(
                (segment) =>
                    segment.harmony.isNotEmpty &&
                    segment.harmony.every((event) => event.isValid),
              ),
          isTrue,
        );
        expect(sections.every((section) => section.profile.isValid), isTrue);
      },
    );

    test(
      'same seed is repeatable and reroll produces another coherent form',
      () {
        List<String> signature(List<SongSection> sections) => [
          for (final section in sections)
            '${section.role.name}:${section.segments.first.durationBars}',
        ];

        final first = SongStructureGenerator.generate(
          chords: ['Am', 'F', 'C', 'G'],
          seed: 4,
        );
        final repeat = SongStructureGenerator.generate(
          chords: ['Am', 'F', 'C', 'G'],
          seed: 4,
        );
        final reroll = SongStructureGenerator.generate(
          chords: ['Am', 'F', 'C', 'G'],
          seed: 5,
        );

        expect(signature(repeat), signature(first));
        expect(signature(reroll), isNot(signature(first)));
        expect(reroll.first.role, SongSectionRole.intro);
        expect(reroll.last.role, SongSectionRole.outro);
      },
    );

    test('rejects invalid chord progressions and section lengths', () {
      expect(
        () => SongStructureGenerator.generate(chords: ['not-a-chord']),
        throwsArgumentError,
      );
      expect(
        () =>
            SongStructureGenerator.generate(chords: ['Am'], barsPerSection: 1),
        throwsArgumentError,
      );
    });
  });
}
