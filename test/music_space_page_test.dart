import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luna_studio/music_space/page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final width in [360.0, 1360.0]) {
    testWidgets('generator remains the primary workspace at $width px', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: MusicWorkspacePage()));
      await tester.pump();

      expect(find.text('Генератор backing track'), findsOneWidget);
      expect(find.text('Гармонія'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('Мікшер'),
        360,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Мікшер доріжок'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Згенерувати акомпанемент'),
        360,
        scrollable: find.byType(Scrollable).first,
      );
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
