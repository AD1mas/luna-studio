import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music_space/seeded_random.dart';

void main() {
  group('SeededRandom', () {
    test('matches the xorshift32 reference vector', () {
      final random = SeededRandom(1);
      expect(
        List.generate(4, (_) => random.nextUint32()),
        [270369, 67634689, 2647435461, 307599695],
      );
    });
    test('repeats the same sequence for the same seed', () {
      final a = SeededRandom(42);
      final b = SeededRandom(42);
      expect(List.generate(32, (_) => a.nextUint32()),
          List.generate(32, (_) => b.nextUint32()));
    });
    test('forked streams are stable and independent', () {
      final random = SeededRandom(7);
      final expected = random.fork('melody').nextUint32();
      expect(expected, 2214721450);
      random.nextUint32();
      random.nextUint32();
      expect(random.fork('melody').nextUint32(), expected);
      expect(SeededRandom(7).fork('bass').nextUint32(), isNot(expected));
    });
    test('weighted selection respects zero weights and validates input', () {
      final random = SeededRandom(3);
      for (var i = 0; i < 50; i++) {
        expect(random.weightedIndex([0, 1, 0]), 1);
      }
      expect(() => random.weightedIndex([0, 0]), throwsArgumentError);
      expect(() => random.nextInt(0), throwsArgumentError);
      expect(() => random.nextInt(0x100000001), throwsArgumentError);
    });
  });
}
