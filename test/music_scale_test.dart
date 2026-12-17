import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/music.dart';

void main() {
  test('all supported scales contain unique pitch classes', () {
    for (final scale in MusicalScale.values) {
      final pitches = ScaleDefinition.pitchClasses(5, scale);
      expect(pitches.toSet().length, pitches.length, reason: scale.name);
      expect(pitches.first, 5, reason: scale.name);
      expect(pitches.every((pitch) => pitch >= 0 && pitch < 12), isTrue);
    }
  });

  test('tonic is normalized into the MIDI pitch-class range', () {
    expect(
      ScaleDefinition.pitchClasses(-3, MusicalScale.major),
      ScaleDefinition.pitchClasses(9, MusicalScale.major),
    );
    expect(
      ScaleDefinition.pitchClasses(21, MusicalScale.major),
      ScaleDefinition.pitchClasses(9, MusicalScale.major),
    );
  });

  test('scale labels are available for every scale', () {
    expect(
      ScaleDefinition.labels.keys.toSet(),
      MusicalScale.values.toSet(),
    );
    expect(
      ScaleDefinition.labels.values.every((label) => label.isNotEmpty),
      isTrue,
    );
  });
}
