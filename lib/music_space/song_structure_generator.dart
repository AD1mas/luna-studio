import 'dart:math' as math;

import '../music/music.dart';
import 'arrangement.dart';
import 'song_project.dart';
import 'seeded_random.dart';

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

    final random = SeededRandom(seed).fork('song-form');
    final includePreChorus = !random.chance(.18);
    final includePostChorus = random.chance(.28);
    final includeInstrumental = random.chance(.42);
    final verseBars = barsPerSection * (random.chance(.22) ? 3 : 2);
    final chorusBars = barsPerSection * (random.chance(.18) ? 3 : 2);
    final bridgeBars = barsPerSection * (random.chance(.25) ? 2 : 1);
    final specs = <_SectionSpec>[
      const _SectionSpec(
        'intro',
        'Інтро',
        SongSectionRole.intro,
        .28,
        .18,
        .28,
        barsPerSection,
        MelodicMotion.sparse,
      ),
      _SectionSpec(
        'verse_1',
        'Куплет 1',
        SongSectionRole.verse,
        .42,
        .30,
        .48,
        verseBars,
        MelodicMotion.balanced,
      ),
      if (includePreChorus)
        const _SectionSpec(
          'pre_chorus',
          'Передприспів',
          SongSectionRole.preChorus,
          .64,
          .62,
          .62,
          barsPerSection,
          MelodicMotion.ascending,
        ),
      _SectionSpec(
        'chorus_1',
        'Приспів 1',
        SongSectionRole.chorus,
        .88,
        .72,
        .82,
        chorusBars,
        MelodicMotion.arch,
      ),
      _SectionSpec(
        'verse_2',
        'Куплет 2',
        SongSectionRole.verse,
        .50,
        .34,
        .52,
        verseBars,
        MelodicMotion.balanced,
      ),
      if (includePostChorus)
        const _SectionSpec(
          'post_chorus',
          'Післяприспів',
          SongSectionRole.postChorus,
          .76,
          .58,
          .70,
          barsPerSection,
          MelodicMotion.leaping,
        ),
      _SectionSpec(
        'chorus_2',
        'Приспів 2',
        SongSectionRole.chorus,
        .92,
        .76,
        .88,
        chorusBars,
        MelodicMotion.arch,
      ),
      if (includeInstrumental)
        const _SectionSpec(
          'instrumental',
          'Інструментал',
          SongSectionRole.instrumental,
          .68,
          .48,
          .58,
          barsPerSection,
          MelodicMotion.leaping,
        ),
      _SectionSpec(
        'bridge',
        'Брідж',
        SongSectionRole.bridge,
        .54,
        .82,
        .46,
        bridgeBars,
        MelodicMotion.descending,
      ),
      _SectionSpec(
        'final_chorus',
        'Фінальний приспів',
        SongSectionRole.finalChorus,
        1,
        .92,
        .94,
        chorusBars,
        MelodicMotion.arch,
      ),
      const _SectionSpec(
        'outro',
        'Аутро',
        SongSectionRole.outro,
        .22,
        .12,
        .24,
        barsPerSection,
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
    final bars = spec.bars;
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
