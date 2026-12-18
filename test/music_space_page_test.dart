import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luna_studio/music_space/page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final width in [360.0, 1360.0]) {
    testWidgets('modular backing workspace works at $width px', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: MusicWorkspacePage()));
      await tester.pumpAndSettle();

      expect(find.text('Бекінг-треки'), findsOneWidget);
      expect(find.text('Гармонія'), findsWidgets);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Генератор backing track'), findsNothing);

      final mainScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Гітарний гриф'),
        220,
        scrollable: mainScrollable,
      );
      expect(find.text('Гітарний гриф'), findsOneWidget);
      await tester.timedDrag(
        mainScrollable,
        const Offset(0, -80),
        const Duration(milliseconds: 400),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Збільшити гриф'));
      await tester.pump();
      expect(find.text('110%'), findsOneWidget);

      await tester.timedDrag(
        mainScrollable,
        const Offset(0, 120),
        const Duration(milliseconds: 400),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Підтвердити акорди'));
      await tester.pumpAndSettle();
      expect(find.text('Підтверджено'), findsOneWidget);

      await tester.tap(find.text('Створити бекінг'));
      await tester.pumpAndSettle();
      expect(find.text('Згенерувати акомпанемент'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Розміщення партій'),
        220,
        scrollable: mainScrollable,
      );
      expect(find.text('Розміщення партій'), findsOneWidget);

      final mixerScrollable = width < 720
          ? mainScrollable
          : find
                .descendant(
                  of: find.byType(ListView).last,
                  matching: find.byType(Scrollable),
                )
                .first;
      await tester.scrollUntilVisible(
        find.text('MASTER'),
        220,
        scrollable: mixerScrollable,
      );
      expect(find.text('MASTER'), findsOneWidget);

      await tester.tap(find.byTooltip('Зберегти бекінг'));
      // The dialog text field requests focus and blinks its caret, so settle
      // the route transition with a fixed pump rather than pumpAndSettle.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField).last, 'Test backing');
      await tester.tap(find.text('Зберегти'));
      // Let the dialog close and the save snackbar expire without waiting
      // for the focused TextField's caret animation to settle.
      await tester.pump(const Duration(seconds: 5));

      await tester.scrollUntilVisible(
        find.text('Мої бекінги'),
        220,
        scrollable: mixerScrollable,
      );
      await tester.tap(find.text('Мої бекінги'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Test backing'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
