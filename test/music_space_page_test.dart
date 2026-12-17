import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music_space/page.dart';

void main() {
  for (final width in [360.0, 1360.0]) {
    testWidgets('generator remains the primary workspace at $width px', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: MusicWorkspacePage()),
      );
      await tester.pump();

      expect(find.text('Генератор backing track'), findsOneWidget);
      expect(find.text('Гармонія'), findsOneWidget);
      expect(find.text('Мікшер доріжок'), findsOneWidget);
      expect(find.text('Згенерувати акомпанемент'), findsOneWidget);

      await tester.tap(find.text('Навчання'));
      await tester.pump();
      expect(find.text('Куточок навчання'), findsOneWidget);

      await tester.tap(find.text('Гриф'));
      await tester.pump();
      expect(find.text('Гітарний гриф'), findsOneWidget);
    });
  }
}
