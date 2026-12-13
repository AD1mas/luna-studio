import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/book.dart';
import 'package:luna_studio/cloud.dart';
import 'package:luna_studio/offline.dart';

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
      await tester.binding.setSurfaceSize(Size(width, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      bool exported = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LibraryRow(
              song: Song('Дуже довга назва пісні для перевірки', '', ''),
              label: 'Інша версія на пристрої',
              same: false,
              edit: () {},
              open: () {},
              export: () => exported = true,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('JSON без нотаток'), findsNothing);
      await tester.tap(find.byTooltip('Дії з піснею'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('JSON без нотаток'));
      await tester.pumpAndSettle();
      expect(exported, isTrue);
    });
  }
}
