import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/shared/appearance.dart';

void main() {
  for (final brightness in Brightness.values) {
    test('readable controls in $brightness', () {
      final theme = lunaTheme(brightness);
      final s = theme.colorScheme;
      void check(Color fg, Color bg) {
        final l = [fg.computeLuminance(), bg.computeLuminance()]..sort();
        expect(
          (l.last + .05) / (l.first + .05),
          greaterThanOrEqualTo(4.5),
          reason: '$fg on $bg',
        );
      }

      for (final fg in [
        s.onSurface,
        s.onSurfaceVariant,
        s.primary,
        s.tertiary,
      ]) {
        for (final overlay in [
          Colors.transparent,
          theme.hoverColor,
          theme.focusColor,
        ]) {
          check(fg, Color.alphaBlend(overlay, s.surface));
        }
      }
      check(s.onPrimary, s.primary);
      final tip = theme.tooltipTheme;
      check(tip.textStyle!.color!, (tip.decoration! as BoxDecoration).color!);
    });
  }
}
