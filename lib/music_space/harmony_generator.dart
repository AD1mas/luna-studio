import '../music/music.dart';
import 'song_project.dart';
import 'seeded_random.dart';

class HarmonyProgressionTemplate {
  final String id, name;
  final List<int> degrees;
  const HarmonyProgressionTemplate({
    required this.id,
    required this.name,
    required this.degrees,
  });
  bool get isValid =>
      id.isNotEmpty &&
      name.trim().isNotEmpty &&
      degrees.isNotEmpty &&
      degrees.length <= 16 &&
      degrees.every((degree) => degree >= 1 && degree <= 7);
}

class HarmonyProgressionCatalog {
  static const pop = HarmonyProgressionTemplate(
    id: 'pop_1_5_6_4',
    name: 'Поп · I–V–vi–IV',
    degrees: [1, 5, 6, 4],
  );
  static const ballad = HarmonyProgressionTemplate(
    id: 'ballad_1_6_4_5',
    name: 'Балада · I–vi–IV–V',
    degrees: [1, 6, 4, 5],
  );
  static const rock = HarmonyProgressionTemplate(
    id: 'rock_1_4_6_5',
    name: 'Рок · I–IV–vi–V',
    degrees: [1, 4, 6, 5],
  );
  static const minor = HarmonyProgressionTemplate(
    id: 'minor_1_6_3_7',
    name: 'Мінор · i–VI–III–VII',
    degrees: [1, 6, 3, 7],
  );
  static const all = [pop, ballad, rock, minor];
}

/// Generates diatonic triads from the selected tonic and scale. It never
/// infers or silently changes the key from the chord progression.
class HarmonyProgressionGenerator {
  static List<Chord> generate({
    required KeyContext key,
    required HarmonyProgressionTemplate template,
  }) {
    if (!key.isValid) throw ArgumentError.value(key.root, 'key.root');
    if (!template.isValid) throw ArgumentError.value(template, 'template');
    final scale = ScaleDefinition.intervals(key.scale);
    if (scale.length != 7)
      throw ArgumentError(
        'Автоматична акордна прогресія потребує семиступеневої гами.',
      );
    return [
      for (final degree in template.degrees)
        _triadForDegree(
          key,
          scale,
          degree - 1,
          harmonicMinorDominant:
              key.mode == MusicalMode.minor &&
              key.scale == MusicalScale.naturalMinor,
        ),
    ];
  }

  /// Creates a functional diatonic progression with a clear tonal cadence.
  ///
  /// The final chord is the tonic. The penultimate chord is selected from
  /// dominant-function degrees, and interior choices depend on the preceding
  /// harmony instead of being sampled independently.
  static List<Chord> generateProcedural({
    required KeyContext key,
    required int seed,
    int length = 4,
  }) {
    if (!key.isValid) throw ArgumentError.value(key.root, 'key.root');
    if (length < 2 || length > 16) {
      throw ArgumentError.value(length, 'length');
    }
    final scale = ScaleDefinition.intervals(key.scale);
    if (scale.length != 7) {
      throw ArgumentError('Procedural harmony requires a seven-note scale.');
    }

    final isMinor = key.mode == MusicalMode.minor;
    final random = SeededRandom(seed).fork('functional-harmony');
    // Tonic is the opening chord in 90% of generated progressions.
    final progression = <int>[
      random.weightedIndex(const [9, 1]) == 0 ? 1 : 6,
    ];

    for (var index = 1; index < length - 1; index++) {
      final previous = progression.last;
      final isCadence = index == length - 2;
      final choices = isCadence
          ? (isMinor ? const [5, 7, 4] : const [5, 7])
          : _functionalSuccessors(previous, isMinor);
      final candidates = choices
          .where((degree) => degree != previous)
          .toList(growable: false);
      final weights = [
        for (final degree in candidates)
          _functionalWeight(degree, isMinor),
      ];
      progression.add(candidates[random.weightedIndex(weights)]);
    }
    progression.add(1);

    return [
      for (final degree in progression)
        _triadForDegree(
          key,
          scale,
          degree - 1,
          harmonicMinorDominant:
              isMinor && key.scale == MusicalScale.naturalMinor,
        ),
    ];
  }

  static List<int> _functionalSuccessors(int previous, bool minor) {
    if (minor) {
      return switch (previous) {
        1 => const [4, 6, 3, 7, 5],
        2 => const [5, 7, 4, 1],
        3 => const [6, 4, 7],
        4 => const [7, 1, 5],
        5 => const [1, 6, 7],
        6 => const [2, 4, 7],
        7 => const [1, 3],
        _ => const [1, 4, 5, 6],
      };
    }
    return switch (previous) {
      1 => const [4, 5, 6, 2, 3],
      2 => const [5, 7, 4, 1],
      3 => const [6, 4, 2],
      4 => const [5, 1, 2, 6],
      5 => const [1, 6],
      6 => const [2, 4, 5, 1],
      7 => const [1, 3],
      _ => const [1, 4, 5, 6],
    };
  }

  static double _functionalWeight(int degree, bool minor) {
    if (degree == 1) return 1.8;
    if (degree == 5) return minor ? 2.4 : 3.2;
    if (degree == 7) return minor ? 2.8 : 3.0;
    if (degree == 4) return 2.2;
    if (degree == 6) return 1.9;
    return 1.0;
  }

  static Chord _triadForDegree(
    KeyContext key,
    List<int> scale,
    int degreeIndex, {
    bool harmonicMinorDominant = false,
  }) {
    final rootInterval = scale[degreeIndex];
    if (harmonicMinorDominant && degreeIndex == 4) {
      final root = (key.root + rootInterval) % 12;
      return Chord(root, '', null, notes[root]);
    }
    final thirdIndex = degreeIndex + 2;
    final fifthIndex = degreeIndex + 4;
    final thirdInterval = scale[thirdIndex % 7] + (thirdIndex >= 7 ? 12 : 0);
    final fifthInterval = scale[fifthIndex % 7] + (fifthIndex >= 7 ? 12 : 0);
    final third = thirdInterval - rootInterval;
    final fifth = fifthInterval - rootInterval;
    final quality = switch ((third, fifth)) {
      (4, 7) => '',
      (3, 7) => 'm',
      (3, 6) => 'dim',
      (4, 8) => 'aug',
      _ => throw StateError('Непідтримувана діатонічна тризвукова структура.'),
    };
    final root = (key.root + rootInterval) % 12;
    return Chord(root, quality, null, notes[root] + quality);
  }
}
