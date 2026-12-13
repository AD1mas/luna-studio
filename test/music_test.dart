import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music.dart';
import 'package:luna_studio/book.dart';

void main() {
  test('Generated shapes contain exactly chord tones', () {
    for (final root in notes) {
      for (final suffix in intervals.keys) {
        final c = Chord.parse(root + suffix)!;
        final f = c.shape;
        expect(
          {
            for (int j = 0; j < 6; j++)
              if (f[j] >= 0) (tuning[j] + f[j]) % 12,
          },
          equals(c.tones.toSet()),
          reason: c.label,
        );
      }
    }
  });
  test('shift and flats', () {
    expect(Chord.parse('Bb', -1)!.label, 'A');
    expect(Chord.parse('Bm', 2)!.label, 'C#m');
    expect(Chord.parse('Em', -12)!.label, 'Em');
  });
  test('restore original lyrics and settings', () {
    final demo = examples();
    demo.first.shift = 2;
    final restored = unpack(pack(demo));
    expect(restored.first.chords.first.label, 'F#m');
    expect(restored.first.body, demo.first.body);
    expect(pack(restored), pack(demo));
    expect(() => unpack('{}'), throwsFormatException);
  });
}
