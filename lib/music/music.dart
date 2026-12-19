import 'dart:math';
import 'dart:typed_data';

const notes = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];

enum MusicalMode { major, minor }

enum MusicalScale {
  major,
  naturalMinor,
  harmonicMinor,
  melodicMinor,
  majorPentatonic,
  minorPentatonic,
  blues,
  dorian,
  phrygian,
  lydian,
  mixolydian,
  locrian,
}

/// Scale intervals are independent from the song's key and its genre.
/// Melodic minor follows the traditional convention: ascending melodic minor,
/// descending natural minor.
class ScaleDefinition {
  static const Map<MusicalScale, List<int>> _ascending = {
    MusicalScale.major: [0, 2, 4, 5, 7, 9, 11],
    MusicalScale.naturalMinor: [0, 2, 3, 5, 7, 8, 10],
    MusicalScale.harmonicMinor: [0, 2, 3, 5, 7, 8, 11],
    MusicalScale.melodicMinor: [0, 2, 3, 5, 7, 9, 11],
    MusicalScale.majorPentatonic: [0, 2, 4, 7, 9],
    MusicalScale.minorPentatonic: [0, 3, 5, 7, 10],
    MusicalScale.blues: [0, 3, 5, 6, 7, 10],
    MusicalScale.dorian: [0, 2, 3, 5, 7, 9, 10],
    MusicalScale.phrygian: [0, 1, 3, 5, 7, 8, 10],
    MusicalScale.lydian: [0, 2, 4, 6, 7, 9, 11],
    MusicalScale.mixolydian: [0, 2, 4, 5, 7, 9, 10],
    MusicalScale.locrian: [0, 1, 3, 5, 6, 8, 10],
  };

  static const Map<MusicalScale, String> labels = {
    MusicalScale.major: 'Мажор (іонійський)',
    MusicalScale.naturalMinor: 'Натуральний мінор (еолійський)',
    MusicalScale.harmonicMinor: 'Гармонічний мінор',
    MusicalScale.melodicMinor: 'Мелодичний мінор',
    MusicalScale.majorPentatonic: 'Мажорна пентатоніка',
    MusicalScale.minorPentatonic: 'Мінорна пентатоніка',
    MusicalScale.blues: 'Блюзова гама',
    MusicalScale.dorian: 'Дорійський лад',
    MusicalScale.phrygian: 'Фригійський лад',
    MusicalScale.lydian: 'Лідійський лад',
    MusicalScale.mixolydian: 'Міксолідійський лад',
    MusicalScale.locrian: 'Локрійський лад',
  };

  static List<int> intervals(MusicalScale scale, {bool descending = false}) {
    if (scale == MusicalScale.melodicMinor && descending) {
      return _ascending[MusicalScale.naturalMinor]!;
    }
    return _ascending[scale]!;
  }

  static List<int> pitchClasses(
    int tonic,
    MusicalScale scale, {
    bool descending = false,
  }) {
    final root = ((tonic % 12) + 12) % 12;
    return intervals(
      scale,
      descending: descending,
    ).map((interval) => (root + interval) % 12).toList(growable: false);
  }
}

const tuning = [40, 45, 50, 55, 59, 64];
const intervals = {
  '': [0, 4, 7],
  'm': [0, 3, 7],
  '7': [0, 4, 7, 10],
  'm7': [0, 3, 7, 10],
  'maj7': [0, 4, 7, 11],
  'sus4': [0, 5, 7],
  'sus2': [0, 2, 7],
  '5': [0, 7],
  '6': [0, 4, 7, 9],
  'm6': [0, 3, 7, 9],
  'add9': [0, 4, 7, 2],
  'madd9': [0, 3, 7, 2],
  '9': [0, 4, 7, 10, 2],
  'm9': [0, 3, 7, 10, 2],
  'maj9': [0, 4, 7, 11, 2],
  '11': [0, 4, 7, 10, 2, 5],
  '13': [0, 4, 10, 2, 9],
  'dim': [0, 3, 6],
  'dim7': [0, 3, 6, 9],
  'aug': [0, 4, 8],
  'm7b5': [0, 3, 6, 10],
  '7sus4': [0, 5, 7, 10],
  '7#9': [0, 4, 7, 10, 3],
};
final token = RegExp(r'\[([^\]\n]*)\]');

String readableNotes(String text) =>
    text.replaceAll('♯', '#').replaceAll('♭', 'b');

class Chord {
  final int root;
  final String kind;
  final int? bass;
  final String? spelling;
  Chord(this.root, this.kind, [this.bass, this.spelling]);
  static Chord? parse(String name, [int shift = 0]) {
    final cleaned = readableNotes(name.trim());
    final m = RegExp(
      r'^([A-Ga-g][#b]?)([^/]*)(?:/([A-Ga-g][#b]?))?$',
    ).firstMatch(cleaned);
    if (m == null) return null;
    final suffix = m[2]!;
    final kind =
        const {
          'M7': 'maj7',
          'min': 'm',
          'sus': 'sus4',
          '+': 'aug',
          '°': 'dim',
          '°7': 'dim7',
          'maj': '',
        }[suffix] ??
        suffix;
    if (!intervals.containsKey(kind)) return null;
    int pitch(String v) =>
        (notes.indexOf(v[0].toUpperCase()) +
            (v.endsWith('#')
                ? 1
                : v.length > 1
                ? -1
                : 0) +
            shift) %
        12;
    String spell(String v) => shift % 12 == 0
        ? v[0].toUpperCase() + v.substring(1)
        : (v.length > 1 && v.endsWith('b')
              ? const [
                  'C',
                  'Db',
                  'D',
                  'Eb',
                  'E',
                  'F',
                  'Gb',
                  'G',
                  'Ab',
                  'A',
                  'Bb',
                  'B',
                ]
              : notes)[pitch(v)];
    final top = m[1]!, low = m[3];
    return Chord(
      pitch(top),
      kind,
      low == null ? null : pitch(low),
      spell(top) + kind + (low == null ? '' : '/${spell(low)}'),
    );
  }

  String get label => spelling ?? notes[root] + kind;
  List<int> get tones => [for (final n in intervals[kind]!) (root + n) % 12];
  // Movable E and A shapes, lowest string first. -1 means muted.
  List<int>? get standard {
    final e = (root - 4) % 12, a = (root - 9) % 12;
    const shapes = {
      '': [
        [0, 2, 2, 1, 0, 0],
        [-1, 0, 2, 2, 2, 0],
      ],
      'm': [
        [0, 2, 2, 0, 0, 0],
        [-1, 0, 2, 2, 1, 0],
      ],
      '7': [
        [0, 2, 0, 1, 0, 0],
        [-1, 0, 2, 0, 2, 0],
      ],
      'm7': [
        [0, 2, 0, 0, 0, 0],
        [-1, 0, 2, 0, 1, 0],
      ],
      'maj7': [
        [0, 2, 1, 1, 0, 0],
        [-1, 0, 2, 1, 2, 0],
      ],
      'sus4': [
        [0, 2, 2, 2, 0, 0],
        [-1, 0, 2, 2, 3, 0],
      ],
      'sus2': [
        [0, 2, 4, 4, 0, 0],
        [-1, 0, 2, 2, 0, 0],
      ],
      '5': [
        [0, 2, 2, -1, -1, -1],
        [-1, 0, 2, 2, -1, -1],
      ],
    };
    const open = {
      'C': [-1, 3, 2, 0, 1, 0],
      'G': [3, 2, 0, 0, 0, 3],
      'D': [-1, -1, 0, 2, 3, 2],
      'Dm': [-1, -1, 0, 2, 3, 1],
      'B7': [-1, 2, 1, 2, 0, 2],
    };
    if (bass != null || !shapes.containsKey(kind)) return null;
    return open[label] ??
        [
          for (final f in shapes[kind]![e <= a ? 0 : 1])
            f < 0 ? -1 : f + min(e, a),
        ];
  }

  static final _cache = <String, List<List<int>>>{};
  List<List<int>> get shapes => _cache.putIfAbsent(label, _generate);
  List<int> get shape => shapes.first;
  List<List<int>> _generate() {
    final normal = standard;
    final results = <List<int>>[if (normal != null) normal];
    final required = {...tones, if (bass != null) bass!};
    if (required.length > 6) required.remove((root + 7) % 12);
    final frets = List.filled(6, -1);
    void search(int string, Set<int> missing, int last, int start, int span) {
      if (results.length >= 4 || missing.length > 6 - string) return;
      if (string == 6) {
        if (missing.isEmpty &&
            !results.any((r) => r.join(',') == frets.join(',')))
          results.add([...frets]);
        return;
      }
      for (int f = start; f <= start + span && f <= 15; f++) {
        final note = tuning[string] + f;
        if (note <= last ||
            !required.contains(note % 12) ||
            (last == 0 && note % 12 != (bass ?? root)))
          continue;
        frets[string] = f;
        search(string + 1, {...missing}..remove(note % 12), note, start, span);
      }
      frets[string] = -1;
      search(string + 1, missing, last, start, span);
    }

    for (int width = 3; width <= 15 && results.length < 4; width++) {
      for (int i = 0; i <= 12 && results.length < 4; i++)
        search(0, required, 0, i, width);
      if (results.isNotEmpty && width >= 4) break;
    }
    return results.isEmpty ? [List.filled(6, -1)] : results;
  }
}

Uint8List clickSample(int midi) {
  const rate = 22050, n = rate ~/ 12;
  final data = ByteData(44 + 2 * n);
  void word(int i, int x) => data.setUint32(i, x, Endian.little);
  void half(int i, int x) => data.setUint16(i, x, Endian.little);
  word(0, 0x46464952);
  word(4, 36 + 2 * n);
  word(8, 0x45564157);
  word(12, 0x20746d66);
  word(16, 16);
  half(20, 1);
  half(22, 1);
  word(24, rate);
  word(28, rate * 2);
  half(32, 2);
  half(34, 16);
  word(36, 0x61746164);
  word(40, 2 * n);
  final frequency = 440 * pow(2, (midi - 69) / 12);
  for (int i = 0; i < n; i++) {
    final t = i / rate;
    final envelope = exp(-65 * t);
    final sample = sin(2 * pi * frequency * t) * envelope;
    half(44 + i * 2, (sample * 22000).round() & 65535);
  }
  return data.buffer.asUint8List();
}

Uint8List strum(
  List<int> midi, {
  Duration duration = const Duration(seconds: 2),
}) {
  const rate = 22050;
  final n = rate * duration.inMicroseconds ~/ Duration.microsecondsPerSecond;
  if (n < 1) throw ArgumentError.value(duration, 'duration');
  final data = ByteData(44 + 2 * n);
  void word(int i, int x) => data.setUint32(i, x, Endian.little);
  void half(int i, int x) => data.setUint16(i, x, Endian.little);
  word(0, 0x46464952);
  word(4, 36 + 2 * n);
  word(8, 0x45564157);
  word(12, 0x20746d66);
  word(16, 16);
  half(20, 1);
  half(22, 1);
  word(24, rate);
  word(28, rate * 2);
  half(32, 2);
  half(34, 16);
  word(36, 0x61746164);
  word(40, 2 * n);
  // One-note backing voices are the hot path. Render directly into the
  // WAV buffer instead of allocating a Float64 mix and making a second pass
  // for peak normalization. The harmonic sum is bounded below the 16-bit
  // clipping threshold at the existing single-note gain.
  if (midi.length == 1) {
    final w = 2 * pi * 440 * pow(2, (midi.single - 69) / 12) / rate;
    for (var i = 0; i < n; i++) {
      final t = i / rate;
      final x = w * i;
      final wave = sin(x) + .34 * sin(2 * x) + .14 * sin(3 * x);
      final envelope = min(1, t * 200) * exp(-3 * t);
      final fadeOut = min(1.0, (n - i) / (rate * .08));
      final sample = (wave * envelope * 13000 * fadeOut)
          .round()
          .clamp(-32768, 32767)
          .toInt();
      half(44 + i * 2, sample & 65535);
    }
    return data.buffer.asUint8List();
  }

  final mix = Float64List(n);
  for (var j = 0; j < midi.length; j++) {
    final w = 2 * pi * 440 * pow(2, (midi[j] - 69) / 12) / rate;
    for (int i = 0; i + j * 590 < n; i++) {
      final t = i / rate, x = w * i;
      mix[i + j * 590] +=
          min(1, t * 200) *
          exp(-3 * t) *
          (sin(x) + .34 * sin(2 * x) + .14 * sin(3 * x));
    }
  }
  final scale = midi.length == 1 ? 13000.0 : 3500.0;
  var peak = 0.0;
  for (final sample in mix) {
    peak = max(peak, (sample * scale).abs());
  }
  final gain = peak > 26200 ? 26200 / peak : 1.0;
  for (int i = 0; i < n; i++) {
    final fadeOut = min(1.0, (n - i) / (rate * .08));
    final sample = (mix[i] * scale * gain * fadeOut)
        .round()
        .clamp(-32768, 32767)
        .toInt();
    half(44 + i * 2, sample & 65535);
  }
  return data.buffer.asUint8List();
}
