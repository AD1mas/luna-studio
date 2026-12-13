import 'dart:math';
import 'dart:typed_data';

const notes = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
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
};
final token = RegExp(r'\[([^\]\n]*)\]');

class Chord {
  final int root;
  final String kind;
  Chord(this.root, this.kind);
  static Chord? parse(String name, [int shift = 0]) {
    final m = RegExp(r'^([A-G])([#b]?)(.*)$').firstMatch(name.trim());
    if (m == null || !intervals.containsKey(m[3])) return null;
    return Chord(
      (notes.indexOf(m[1]!) +
              (m[2] == 'b'
                  ? -1
                  : m[2] == '#'
                  ? 1
                  : 0) +
              shift) %
          12,
      m[3]!,
    );
  }

  String get label => notes[root] + kind;
  List<int> get tones => [for (final n in intervals[kind]!) (root + n) % 12];
  // Movable E and A shapes, lowest string first. -1 means muted.
  List<int> get shape {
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
    return open[label] ??
        [
          for (final f in shapes[kind]![e <= a ? 0 : 1])
            f < 0 ? -1 : f + min(e, a),
        ];
  }
}

Uint8List strum(List<int> midi) {
  const rate = 22050, n = rate * 2;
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
  for (int i = 0; i < n; i++) {
    half(
      44 + i * 2,
      (mix[i] * (midi.length == 1 ? 13000 : 3500)).round() & 65535,
    );
  }
  return data.buffer.asUint8List();
}
