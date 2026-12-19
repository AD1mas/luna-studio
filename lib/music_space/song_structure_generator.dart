import 'dart:math' as math;

import '../music/music.dart';
import 'arrangement.dart';
import 'song_project.dart';

/// Builds a complete, coherent song form. The seed changes the arrangement
/// of sections and their musical profiles, not merely their display names.
class SongStructureGenerator {
  static List<SongSection> generate({
    required List<String> chords,
    int seed = 0,
    int barsPerSection = 4,
    int ticksPerBar = defaultTicksPerQuarter * 4,
  }) {
    if (barsPerSection < 2 || barsPerSection > 16 || ticksPerBar < 1) {
      throw ArgumentError.value(barsPerSection, 'barsPerSection');
    }
    final progression = chords
        .map(Chord.parse)
        .whereType<Chord>()
        .map((chord) => chord.label)
        .toList(growable: false);
    if (progression.isEmpty) {
      throw ArgumentError.value(
        chords,
        'chords',
        'At least one valid chord is required.',
      );
    }

    final variation = seed.abs() % 3;
    final specs = <_SectionSpec>[
      const _SectionSpec(
        'intro',
        'Інтро',
        SongSectionRole.intro,
        .28,
        .18,
        .28,
        4,
        MelodicMotion.sparse,
      ),
      const _SectionSpec(
        'verse_1',
        'Куплет 1',
        SongSectionRole.verse,
        .42,
        .30,
        .48,
        8,
        MelodicMotion.balanced,
      ),
      if (variation != 1)
        const _SectionSpec(
          'pre_chorus',
          'Передприспів',
          SongSectionRole.preChorus,
          .64,
          .62,
          .62,
          4,
          MelodicMotion.ascending,
        ),
      const _SectionSpec(
        'chorus_1',
        'Приспів 1',
        SongSectionRole.chorus,
        .88,
        .72,
        .82,
        8,
        MelodicMotion.arch,
      ),
      const _SectionSpec(
        'verse_2',
        'Куплет 2',
        SongSectionRole.verse,
        .50,
        .34,
        .52,
        8,
        MelodicMotion.balanced,
      ),
      if (variation == 2)
        const _SectionSpec(
          'post_chorus',
          'Післяприспів',
          SongSectionRole.postChorus,
          .76,
          .58,
          .70,
          4,
          MelodicMotion.leaping,
        ),
      const _SectionSpec(
        'chorus_2',
        'Приспів 2',
        SongSectionRole.chorus,
        .92,
        .76,
        .88,
        8,
        MelodicMotion.arch,
      ),
      if (variation != 0)
        const _SectionSpec(
          'instrumental',
          'Інструментал',
          SongSectionRole.instrumental,
          .68,
          .48,
          .58,
          4,
          MelodicMotion.leaping,
        ),
      const _SectionSpec(
        'bridge',
        'Брідж',
        SongSectionRole.bridge,
        .54,
        .82,
        .46,
        4,
        MelodicMotion.descending,
      ),
      const _SectionSpec(
        'final_chorus',
        'Фінальний приспів',
        SongSectionRole.finalChorus,
        1,
        .92,
        .94,
        8,
        MelodicMotion.arch,
      ),
      const _SectionSpec(
        'outro',
        'Аутро',
        SongSectionRole.outro,
        .22,
        .12,
        .24,
        4,
        MelodicMotion.descending,
      ),
    ];

    return [
      for (var index = 0; index < specs.length; index++)
        _buildSection(
          specs[index],
          index,
          progression,
          barsPerSection,
          ticksPerBar,
          seed,
        ),
    ];
  }

  static SongSection _buildSection(
    _SectionSpec spec,
    int sectionIndex,
    List<String> progression,
    int barsPerSection,
    int ticksPerBar,
    int seed,
  ) {
    final bars = spec.bars == 4 ? barsPerSection : spec.bars;
    final totalTicks = bars * ticksPerBar;
    final chordCount = math.min(progression.length, math.min(4, bars)).toInt();
    final harmony = <HarmonyEvent>[
      for (var index = 0; index < chordCount; index++)
        HarmonyEvent(
          id: 's${seed}_${spec.id}_h$index',
          chord: progression[(sectionIndex + index) % progression.length],
          startTick: index * totalTicks ~/ chordCount,
          durationTicks:
              (index + 1) * totalTicks ~/ chordCount -
              index * totalTicks ~/ chordCount,
          origin: HarmonyOrigin.automatic,
        ),
    ];
    final segment = MusicalSegment(
      id: 's${seed}_${spec.id}_segment',
      name: spec.name,
      durationBars: bars,
      harmony: harmony,
    );
    return SongSection(
      id: 's${seed}_${spec.id}',
      name: spec.name,
      role: spec.role,
      profile: SectionGenerationProfile(
        energy: spec.energy,
        density: spec.density,
        tension: spec.tension,
        melodicMotion: spec.motion,
      ),
      segments: [segment],
    );
  }
}

class _SectionSpec {
  const _SectionSpec(
    this.id,
    this.name,
    this.role,
    this.energy,
    this.tension,
    this.density,
    this.bars,
    this.motion,
  );

  final String id, name;
  final SongSectionRole role;
  final double energy, tension, density;
  final int bars;
  final MelodicMotion motion;
}
