import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/shared/art.dart';

void main() {
  testWidgets('all dialog actions remain reachable with little height', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 310);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var clicked = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LunaDialog(
            title: const Text('Змінилися обидві версії'),
            content: Text('Довгий текст пісні. ' * 40),
            actions: [
              TextButton(onPressed: () {}, child: const Text('Назад')),
              FilledButton(
                onPressed: () => clicked = true,
                child: const Text('Зберегти обидві'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    expect(clicked, isTrue);
    expect(tester.takeException(), isNull);
  });
}
