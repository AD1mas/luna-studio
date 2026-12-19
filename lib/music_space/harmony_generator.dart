import '../music/music.dart';
import 'song_project.dart';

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
        _triadForDegree(key, scale, degree - 1),
    ];
  }

  static Chord _triadForDegree(
    KeyContext key,
    List<int> scale,
    int degreeIndex,
  ) {
    final rootInterval = scale[degreeIndex];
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
