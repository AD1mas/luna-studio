import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luna_studio/music_space/page.dart';
import 'package:luna_studio/music/music.dart';
import 'package:luna_studio/music_space/fretboard.dart';
import 'package:luna_studio/music_space/fretboard_workspace.dart';

Future<void> openWorkspaceView(
  WidgetTester tester,
  double width,
  String tooltip,
) async {
  if (width < 600) {
    await tester.tap(find.byTooltip('Розділи робочого простору'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tooltip).last);
  } else {
    await tester.tap(find.byTooltip(tooltip));
  }
  await tester.pumpAndSettle();
}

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

      expect(find.text('Backing Track Studio'), findsOneWidget);
      expect(find.text('Інтро'), findsWidgets);
      expect(find.text('Куплет 1'), findsWidgets);
      expect(find.text('Приспів 1'), findsWidgets);
      expect(find.byType(NavigationBar), findsNothing);
      if (width < 600) {
        expect(find.byTooltip('Розділи робочого простору'), findsOneWidget);
      } else {
        expect(find.byTooltip('Таймлайн сегментів'), findsOneWidget);
        expect(find.byTooltip('Повна звукова доріжка'), findsOneWidget);
        expect(find.byTooltip('Інструменти'), findsOneWidget);
      }
      expect(find.byTooltip('Згорнути панель'), findsNothing);
      expect(find.byTooltip('Змінити ширину панелі'), findsNothing);
      expect(find.text('Генератор backing track'), findsNothing);

      final mainScrollable = find.byType(Scrollable).first;
      expect(find.text('120'), findsOneWidget);
      expect(find.text('Гармонію не обрано'), findsOneWidget);
      expect(find.text('Жанр:'), findsOneWidget);
      expect(find.text('Акустика'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Жанр:')).dy,
        lessThan(tester.getTopLeft(find.text('Тональність:')).dy),
      );
      // The floating fretboard is opt-in and the top-right toggle controls
      // only its visibility; the workspace itself remains mounted.
      expect(find.text('Гриф'), findsNothing);
      await tester.tap(find.byTooltip('Показати гриф'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Гриф'), findsOneWidget);
      expect(find.text('Налаштування'), findsNothing);
      expect(find.text('A мінор'), findsNWidgets(2));
      expect(find.text('Мінорна пентатоніка'), findsOneWidget);
      expect(find.text('Тональність:'), findsNWidgets(2));
      expect(
        tester
            .widget<FretboardView>(find.byType(FretboardView))
            .highlightPitchClasses,
        containsAll([9, 0, 2, 4, 7]),
      );
      final fretboardWindow = find.byType(FretboardWorkspace);
      final windowWidthBeforeZoom = tester.getSize(fretboardWindow).width;
      final fretboardScroll = find
          .descendant(
            of: find.byType(FretboardView),
            matching: find.byType(Scrollable),
          )
          .first;
      expect(
        tester.state<ScrollableState>(fretboardScroll).position.maxScrollExtent,
        closeTo(0, .1),
      );
      final fretboardDragHandle = find.text('Гриф');
      final initialFretboardPosition = tester.getTopLeft(fretboardDragHandle);
      final drag = await tester.startGesture(
        tester.getCenter(fretboardDragHandle),
      );
      for (var i = 0; i < 40; i++) {
        await drag.moveBy(const Offset(2, 1));
      }
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(fretboardDragHandle).dx,
        greaterThan(initialFretboardPosition.dx + 40),
      );
      expect(
        tester.getTopLeft(fretboardDragHandle).dy,
        greaterThan(initialFretboardPosition.dy + 20),
      );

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
      expect(
        tester.getSize(fretboardWindow).width,
        greaterThan(windowWidthBeforeZoom),
      );
      await tester.tap(find.byTooltip('Зменшити гриф'));
      await tester.pump();
      expect(find.text('100%'), findsOneWidget);

      final movedFretboardPosition = tester.getTopLeft(fretboardDragHandle);
      final minusCenter = tester.getCenter(find.byTooltip('Зменшити гриф'));
      final plusCenter = tester.getCenter(find.byTooltip('Збільшити гриф'));
      final fullscreenCenter = tester.getCenter(
        find.byTooltip('Відкрити гриф на весь екран'),
      );
      expect(minusCenter.dy, closeTo(plusCenter.dy, 1));
      expect(plusCenter.dy, closeTo(fullscreenCenter.dy, 1));
      await tester.tap(find.byTooltip('Приховати гриф'));
      await tester.pumpAndSettle();
      expect(find.text('Гриф'), findsNothing);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.text('Backing Track Studio'), findsOneWidget);
      expect(find.text('ТАЙМЛАЙН КОМПОЗИЦІЇ'), findsOneWidget);
      await tester.drag(mainScrollable, const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Показати гриф'));
      await tester.pumpAndSettle();
      expect(find.text('Гриф'), findsOneWidget);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.text('Backing Track Studio'), findsOneWidget);
      expect(tester.getTopLeft(fretboardDragHandle), movedFretboardPosition);

      await openWorkspaceView(tester, width, 'Інструменти');
      expect(find.text('Не обрано'), findsOneWidget);
      final confirmButton = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Підтвердити акорди'),
      );
      expect(confirmButton.onPressed, isNotNull);
      confirmButton.onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('Підтверджено'), findsOneWidget);
      await tester.tap(find.byTooltip('Приховати гриф'));
      await tester.pumpAndSettle();
      expect(find.text('MASTER'), findsOneWidget);
      expect(find.text('Backing Track Studio'), findsOneWidget);
      await openWorkspaceView(tester, width, 'Таймлайн сегментів');

      await tester.scrollUntilVisible(
        find.text('Створити бекінг'),
        220,
        scrollable: mainScrollable,
      );
      final createBackingButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Створити бекінг'),
      );
      expect(createBackingButton.onPressed, isNotNull);
      createBackingButton.onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('Оновити Мелодія'), findsOneWidget);
      expect(find.text('Оновити Бас'), findsOneWidget);
      expect(find.text('Оновити Гармонія'), findsOneWidget);
      expect(find.text('Оновити Ударні'), findsOneWidget);
      expect(find.text('Згенерувати акомпанемент'), findsNothing);
      expect(find.text('ГЕНЕРАЦІЯ БЕКІНГУ'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('transport-seek-slider')),
        findsOneWidget,
      );
      expect(find.byTooltip('Інтро'), findsWidgets);
      final seekSlider = tester.widget<Slider>(
        find.byKey(const ValueKey('transport-seek-slider')),
      );
      expect(seekSlider.onChanged, isNotNull);
      seekSlider.onChanged!(.5);
      await tester.pump();
      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('transport-seek-slider')))
            .value,
        closeTo(.5, .01),
      );
      final updatedSeekSlider = tester.widget<Slider>(
        find.byKey(const ValueKey('transport-seek-slider')),
      );
      updatedSeekSlider.onChangeEnd!(.5);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('ТАЙМЛАЙН КОМПОЗИЦІЇ'),
        220,
        scrollable: mainScrollable,
      );
      expect(find.text('ТАЙМЛАЙН КОМПОЗИЦІЇ'), findsOneWidget);
      expect(find.text('Фінальний приспів'), findsWidgets);
      final segmentsTile = find.text('Сегменти · 1').first;
      await tester.ensureVisible(segmentsTile);
      await tester.pumpAndSettle();
      await tester.tap(segmentsTile);
      await tester.pumpAndSettle();
      expect(find.text('ГАРМОНІЯ'), findsWidgets);

      await openWorkspaceView(tester, width, 'Повна звукова доріжка');
      expect(find.text('ПОВНА ЗВУКОВА ДОРІЖКА'), findsOneWidget);
      expect(find.text('Інтро'), findsWidgets);

      await openWorkspaceView(tester, width, 'Інструменти');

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
      final savedBackingsHeading = find.text('Мої бекінги');
      await tester.ensureVisible(savedBackingsHeading);
      await tester.pumpAndSettle();
      await tester.tap(savedBackingsHeading);
      await tester.pumpAndSettle();
      expect(find.text('Test backing'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('fretboard controls update compact and fullscreen views', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 850);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: MusicWorkspacePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Показати гриф'));
    await tester.pumpAndSettle();

    var root = tester.widget<DropdownButton<int>>(
      find.byKey(const ValueKey('fretboard-root-selector')),
    );
    expect(root.value, 9);
    root.onChanged!(2);
    await tester.pumpAndSettle();
    expect(
      tester.widget<FretboardView>(find.byType(FretboardView)).rootPitchClass,
      2,
    );

    var scale = tester.widget<DropdownButton<MusicalScale>>(
      find.byKey(const ValueKey('fretboard-scale-selector')),
    );
    scale.onChanged!(MusicalScale.major);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FretboardView>(find.byType(FretboardView))
          .highlightPitchClasses,
      containsAll([2, 4, 6, 7, 9, 11, 1]),
    );

    await tester.tap(find.byTooltip('Відкрити гриф на весь екран'));
    await tester.pumpAndSettle();
    var fullRoot = tester.widget<DropdownButton<int>>(
      find.byKey(const ValueKey('fretboard-fullscreen-root-selector')),
    );
    expect(fullRoot.value, 2);
    fullRoot.onChanged!(7);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FretboardView>(find.byType(FretboardView).last)
          .rootPitchClass,
      7,
    );

    var fullScale = tester.widget<DropdownButton<MusicalScale>>(
      find.byKey(const ValueKey('fretboard-fullscreen-scale-selector')),
    );
    fullScale.onChanged!(MusicalScale.harmonicMinor);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FretboardView>(find.byType(FretboardView).last)
          .highlightPitchClasses,
      containsAll([7, 9, 10, 0, 2, 3, 6]),
    );

    Navigator.of(tester.element(find.text('Гриф').last)).pop();
    await tester.pumpAndSettle();
    root = tester.widget<DropdownButton<int>>(
      find.byKey(const ValueKey('fretboard-root-selector')),
    );
    scale = tester.widget<DropdownButton<MusicalScale>>(
      find.byKey(const ValueKey('fretboard-scale-selector')),
    );
    expect(root.value, 7);
    expect(scale.value, MusicalScale.harmonicMinor);
    expect(tester.takeException(), isNull);
  });

  testWidgets('workspace navigation switches between focused work areas', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: MusicWorkspacePage()));
    await tester.pumpAndSettle();

    expect(find.text('ГЕНЕРАЦІЯ БЕКІНГУ'), findsOneWidget);
    await tester.tap(find.byTooltip('Повна звукова доріжка'));
    await tester.pumpAndSettle();
    expect(find.text('ГЕНЕРАЦІЯ БЕКІНГУ'), findsNothing);
    expect(find.text('ПОВНА ЗВУКОВА ДОРІЖКА'), findsOneWidget);
    expect(find.text('Інтро'), findsWidgets);

    await tester.tap(find.byTooltip('Інструменти'));
    await tester.pumpAndSettle();
    expect(find.text('MASTER'), findsOneWidget);
    expect(find.text('ГЕНЕРАЦІЯ БЕКІНГУ'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
