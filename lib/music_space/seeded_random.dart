/// Stable pseudo-random source for reproducible music generation.
class SeededRandom {
  static const int _mask = 0xffffffff;
  static const int _nonZeroSeed = 0x6d2b79f5;
  final int _originSeed;
  int _state;
  SeededRandom(int seed)
    : _originSeed = seed & _mask,
      _state = (seed & _mask) == 0 ? _nonZeroSeed : seed & _mask;

  int nextUint32() {
    var value = _state;
    value ^= (value << 13) & _mask;
    value ^= value >>> 17;
    value ^= (value << 5) & _mask;
    _state = value & _mask;
    return _state;
  }

  double nextDouble() => nextUint32() / 0x100000000;

  int nextInt(int maxExclusive) {
    if (maxExclusive <= 0 || maxExclusive > 0x100000000) {
      throw ArgumentError.value(maxExclusive, 'maxExclusive');
    }
    // Rejection sampling avoids modulo bias and stays identical on VM/Web.
    final range = 0x100000000;
    final limit = range - (range % maxExclusive);
    var value = nextUint32();
    while (value >= limit) {
      value = nextUint32();
    }
    return value % maxExclusive;
  }

  bool chance(double probability) {
    if (!probability.isFinite || probability < 0 || probability > 1) {
      throw ArgumentError.value(probability, 'probability');
    }
    return nextDouble() < probability;
  }

  int weightedIndex(List<num> weights) {
    if (weights.isEmpty || weights.any((w) => !w.isFinite || w < 0)) {
      throw ArgumentError.value(weights, 'weights');
    }
    final total = weights.fold<double>(0, (sum, w) => sum + w.toDouble());
    if (total <= 0 || !total.isFinite) throw ArgumentError.value(weights, 'weights');
    final target = nextDouble() * total;
    var cumulative = 0.0;
    for (var i = 0; i < weights.length; i++) {
      cumulative += weights[i].toDouble();
      if (target < cumulative) return i;
    }
    return weights.length - 1;
  }

  T choose<T>(List<T> values) {
    if (values.isEmpty) throw ArgumentError.value(values, 'values');
    return values[nextInt(values.length)];
  }

  /// Multiplies 32-bit values modulo 2^32 using exact 16-bit products.
  /// This avoids precision differences in JavaScript's numeric representation.
  static int _multiply32(int left, int right) {
    final lowLeft = left & 0xffff;
    final highLeft = (left >> 16) & 0xffff;
    final lowRight = right & 0xffff;
    final highRight = (right >> 16) & 0xffff;
    final lowProduct = lowLeft * lowRight;
    final crossProduct = highLeft * lowRight + lowLeft * highRight;
    return (lowProduct + ((crossProduct & 0xffff) << 16)) & _mask;
  }

  /// Derives a stable 32-bit seed without consuming this stream.
  int deriveSeed(String label) => fork(label).nextUint32();

  /// Creates a named independent stream without consuming this stream.
  SeededRandom fork(String label) {
    if (label.isEmpty) throw ArgumentError.value(label, 'label');
    var hash = 0x811c9dc5;
    for (final unit in '$_originSeed:$label'.codeUnits) {
      hash ^= unit;
      hash = _multiply32(hash, 0x01000193);
    }
    return SeededRandom(hash);
  }
}
