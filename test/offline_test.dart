import 'package:luna_studio/shared/appearance.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/music/book.dart';
import 'package:luna_studio/studio/studio.dart';
import 'package:luna_studio/library/models.dart';
import 'package:luna_studio/library/vault.dart';
import 'package:luna_studio/core/storage/offline.dart';

void main() {
  test('cache round trip including notes and empty shelf', () {
    for (final songs in [<Song>[], examples()]) {
      final raw = OfflineBook('owner', songs).encode();
      final book = OfflineBook.decode(raw)!;
      expect(book.uid, 'owner');
      expect(pack(book.songs), pack(songs));
    }
    expect(OfflineBook.decode(null), isNull);
  });
  for (final width in [320.0, 1360.0]) {
    testWidgets('compact actions at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 740);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      vault = Vault();
      vault.current.tracks.add(Track(examples().first));
      await tester.pumpWidget(
        MaterialApp(
          theme: lunaTheme(width < 700 ? Brightness.light : Brightness.dark),
          home: const Studio(openFilesOnStart: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Файли'), findsOneWidget);
      await tester.tap(find.byTooltip('Кошик'));
      await tester.pumpAndSettle();
      expect(find.text('Кошик порожній.'), findsOneWidget);
      await tester.pump();
    });
  }
}
