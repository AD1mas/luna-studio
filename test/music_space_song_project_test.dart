import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/music.dart';
import 'package:luna_studio/music_space/arrangement.dart';
import 'package:luna_studio/music_space/song_project.dart';

void main() {
  group('BackingProject', () {
    MusicArrangement arrangement() => const MusicArrangement(
      id: 'legacy-arr',
      songId: 'song',
      name: 'Demo',
      bpm: 96,
      meterNumerator: 4,
      meterDenominator: 4,
      loopEndTick: 15360,
      keyRoot: 9,
      keyMode: MusicalMode.minor,
      sourceChords: ['Am', 'F', 'C', 'G'],
      barsPerChord: 1,
      tracks: [
        ArrangementTrack(
          id: 'bass',
          name: 'Бас',
          kind: ArrangementTrackKind.bass,
        ),
        ArrangementTrack(
          id: 'melody',
          name: 'Мелодія',
          kind: ArrangementTrackKind.melody,
        ),
      ],
      notes: [
        ArrangementNote(
          id: 'bass_1',
          trackId: 'bass',
          startTick: 0,
          durationTicks: 960,
          midi: 45,
        ),
        ArrangementNote(
          id: 'melody_1',
          trackId: 'melody',
          startTick: 960,
          durationTicks: 240,
          midi: 69,
        ),
      ],
    );

    test('round-trips section and segment hierarchy with local harmony', () {
      final project = BackingProject(
        id: 'project',
        name: 'Song',
        arrangement: arrangement(),
        seed: 314159,
        generatorVersion: '2',
        keyContext: const KeyContext(root: 9, scale: MusicalScale.naturalMinor),
        sections: [
          SongSection(
            id: 'verse',
            name: 'Куплет',
            role: SongSectionRole.verse,
            segments: [
              const MusicalSegment(
                id: 'verse-a',
                name: 'Основна тема',
                durationBars: 4,
                harmony: [
                  HarmonyEvent(
                    id: 'h1',
                    chord: 'Am',
                    startTick: 0,
                    durationTicks: 3840,
                  ),
                  HarmonyEvent(
                    id: 'h2',
                    chord: 'F',
                    startTick: 3840,
                    durationTicks: 3840,
                  ),
                  HarmonyEvent(
                    id: 'h3',
                    chord: 'C',
                    startTick: 7680,
                    durationTicks: 3840,
                  ),
                  HarmonyEvent(
                    id: 'h4',
                    chord: 'G',
                    startTick: 11520,
                    durationTicks: 3840,
                  ),
                ],
                partStates: [
                  PartGenerationState(
                    trackId: 'bass',
                    seed: 42,
                    generatorVersion: '1',
                    locked: true,
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      expect(project.isValid, isTrue);
      final restored = BackingProjectCodec.decode(
        BackingProjectCodec.encode(project),
      );
      expect(restored.sections.single.role, SongSectionRole.verse);
      expect(restored.sections.single.segments.single.harmony, hasLength(4));
      expect(
        restored.sections.single.segments.single.partStates.single.locked,
        isTrue,
      );
      expect(restored.keyContext!.pitchClasses, [9, 11, 0, 2, 4, 5, 7]);
      expect(restored.segmentPlacements.single.startTick, 0);
      expect(restored.segmentPlacements.single.endTick, 15360);
      expect(restored.arrangement.notes, hasLength(2));
      expect(restored.seed, 314159);
      expect(restored.generatorVersion, '2');
    });

    test(
      'migrates a legacy one-loop arrangement without changing note events',
      () {
        final old = arrangement();
        final migrated = BackingProject.fromLegacyArrangement(old);
        expect(migrated.isValid, isTrue);
        expect(migrated.sections.single.role, SongSectionRole.custom);
        expect(migrated.sections.single.segments.single.durationBars, 4);
        expect(migrated.sections.single.segments.single.harmony, hasLength(4));
        expect(migrated.arrangement.notes, old.notes);
        expect(migrated.arrangement.loopEndTick, old.loopEndTick);
        expect(migrated.keyContext!.scale, MusicalScale.naturalMinor);
      },
    );

    test('rejects invalid harmony ranges and project timeline lengths', () {
      final invalidHarmony = BackingProject(
        id: 'bad',
        name: 'Bad',
        arrangement: arrangement(),
        sections: [
          SongSection(
            id: 'verse',
            name: 'Verse',
            role: SongSectionRole.verse,
            segments: [
              const MusicalSegment(
                id: 'segment',
                name: 'Segment',
                durationBars: 4,
                harmony: [
                  HarmonyEvent(
                    id: 'outside',
                    chord: 'Am',
                    startTick: 15000,
                    durationTicks: 1000,
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      final shortTimeline = BackingProject(
        id: 'bad-length',
        name: 'Bad length',
        arrangement: arrangement(),
        sections: [
          const SongSection(
            id: 'verse',
            name: 'Verse',
            role: SongSectionRole.verse,
            segments: [
              MusicalSegment(id: 'one-bar', name: 'Short', durationBars: 1),
            ],
          ),
        ],
      );
      expect(invalidHarmony.isValid, isFalse);
      expect(shortTimeline.isValid, isFalse);
      expect(
        () => BackingProjectCodec.encode(invalidHarmony),
        throwsArgumentError,
      );
    });

    test('validates section profiles and unique part-state ids', () {
      final project = BackingProject(
        id: 'invalid-profile',
        name: 'Invalid profile',
        arrangement: arrangement(),
        sections: [
          SongSection(
            id: 'verse',
            name: 'Verse',
            role: SongSectionRole.verse,
            profile: const SectionGenerationProfile(energy: 1.5),
            segments: [
              const MusicalSegment(
                id: 'segment',
                name: 'Segment',
                durationBars: 4,
                partStates: [
                  PartGenerationState(
                    trackId: 'bass',
                    seed: 1,
                    generatorVersion: '1',
                  ),
                  PartGenerationState(
                    trackId: 'bass',
                    seed: 2,
                    generatorVersion: '1',
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      expect(project.isValid, isFalse);
    });
  });
}
