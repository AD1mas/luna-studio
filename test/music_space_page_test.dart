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

      expect(find.text('Backing Studio'), findsOneWidget);
      expect(find.text('Гармонія'), findsWidgets);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Генератор backing track'), findsNothing);

      final mainScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Гітарний гриф'),
        220,
        scrollable: mainScrollable,
      );
      await tester.tap(find.text('Гітарний гриф'));
      await tester.pumpAndSettle();

      final zoomButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip('Збільшити гриф'),
          matching: find.byType(IconButton),
        ),
      );
      expect(zoomButton.onPressed, isNotNull);
      zoomButton.onPressed!();
      await tester.pump();
      expect(find.text('110%'), findsOneWidget);

      final confirmButton = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Підтвердити акорди'),
      );
      expect(confirmButton.onPressed, isNotNull);
      confirmButton.onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('Підтверджено'), findsOneWidget);

      await tester.tap(find.text('Створити бекінг'));
      await tester.pumpAndSettle();
      expect(find.text('Згенерувати акомпанемент'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('ТАЙМЛАЙН СЕГМЕНТА'),
        220,
        scrollable: mainScrollable,
      );
      expect(find.text('ТАЙМЛАЙН СЕГМЕНТА'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('MASTER'),
        220,
        scrollable: mainScrollable,
      );
      expect(find.text('MASTER'), findsOneWidget);

      await tester.tap(find.byTooltip('Зберегти бекінг'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField).last, 'Test backing');
      await tester.tap(find.text('Зберегти'));
      await tester.pump(const Duration(seconds: 5));

      await tester.scrollUntilVisible(
        find.text('Мої бекінги'),
        220,
        scrollable: mainScrollable,
      );
      await tester.tap(find.text('Мої бекінги'));
      await tester.pumpAndSettle();
      expect(find.text('Test backing'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('workspace panels can collapse and restore their compact state', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: MusicWorkspacePage()));
    await tester.pumpAndSettle();

    final collapseButton = find.byTooltip('Згорнути панель').first;
    await tester.ensureVisible(collapseButton);
    await tester.tap(collapseButton);
    await tester.pumpAndSettle();

    expect(find.text('Гармонія'), findsWidgets);
    expect(find.byTooltip('Згорнути панель'), findsNWidgets(6));
    expect(tester.takeException(), isNull);
  });
}
