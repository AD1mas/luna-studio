import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:luna_studio/shared/appearance.dart';
import 'package:luna_studio/music/book.dart';
import 'package:luna_studio/studio/editor.dart';
import 'package:luna_studio/library/models.dart';
import 'package:luna_studio/library/vault.dart';
import 'package:luna_studio/music/music.dart';
import 'package:luna_studio/music/score.dart';
import 'package:luna_studio/sync/sync.dart';
import 'sync_test.dart' show Fake, noDialog, sample;

void main() {
  test('authored spelling, aliases, inversion bass and transposition', () {
    expect(Chord.parse('B♭m')!.label, 'Bbm');
    expect(Chord.parse('F♯m7')!.label, 'F#m7');
    expect(Chord.parse('D/F#', 2)!.label, 'E/G#');
    for (final label in ['D/F#', 'C/G', 'Am/E', 'G/B', 'D/C#', 'F#m7/A']) {
      final c = Chord.parse(label)!;
      for (final f in c.shapes) {
        final i = f.indexWhere((v) => v >= 0);
        expect((tuning[i] + f[i]) % 12, c.bass);
      }
    }
  });
  test('import lists, aligned lines, ChordPro, section and capo', () {
    expect(convertScore('Am, C, F, E\nТекст'), '[Am] [C] [F] [E]\nТекст');
    expect(convertScore('Bm      D\nВечір і ранок'), '[Bm]Вечір і [D]ранок');
    expect(convertScore('{soc}\n[F#m]Ніч\n{eoc}'), '# Приспів\n[F#m]Ніч');
    expect(section.firstMatch('#Куплет')![1], 'Куплет');
    expect(section.hasMatch('[F#]Ніч'), false);
    expect(withCapo(withCapo('Текст', 3), 0), 'Текст');
  });
  test('discarded drafts stay in the local bin and can be restored', () {
    final library = Library();
    final draft = sample('Unsaved draft')..title = 'Unsaved draft';
    library.drafts['draft-1'] = draft;
    library.discardDraft('draft-1');
    expect(library.drafts, isEmpty);
    expect(library.draftTrash['draft-1']!.title, 'Unsaved draft');

    final encoded = jsonEncode(library.toJson());
    final reloaded = Library.from(
      Map<String, dynamic>.from(jsonDecode(encoded) as Map),
    );
    expect(reloaded.drafts, isEmpty);
    expect(reloaded.draftTrash['draft-1']!.title, 'Unsaved draft');

    final restored = reloaded.restoreDraft('draft-1');
    expect(restored!.title, 'Unsaved draft');
    expect(reloaded.draftTrash, isEmpty);
    expect(reloaded.drafts['draft-1']!.title, 'Unsaved draft');
  });

  test(
    'permanent purge creates a tombstone and blocks re-download',
    () async {
      final f = Fake();
      await f.push('remote', sample('first'), 0);
      final l = Library();
      await reconcile(l, f, noDialog);
      final t = l.active.single;
      l.purge(t);
      expect(l.active.single, t);
      t.trash = true;
      l.purge(t);
      final restored = Library.from(l.toJson());
      await reconcile(restored, f, noDialog);
      expect(restored.tracks, isEmpty);
      expect(f.db, isEmpty);
      expect(f.tombstones, contains('remote'));
      await expectLater(
        f.push('remote', sample('second'), 0),
        throwsStateError,
      );
      await reconcile(restored, f, noDialog);
      expect(restored.tracks, isEmpty);
    },
  );
  test(
    'full sync adopts matching ID and skips duplicate cloud content',
    () async {
      final f = Fake();
      await f.push('a', sample('abc'), 0);
      await f.push('b', sample('abc'), 0);
      final l = Library()..tracks.add(Track(sample('abc')));
      await reconcile(l, f, noDialog);
      expect(l.active.single.id, 'a');
      expect(f.writes, 2);
    },
  );
  test('muting, custom shapes and trash survive reload without export', () {
    final v = Vault();
    final t = Track(sample('Song'), trash: true);
    t.fingers['Am'] = [-1, 0, 2, 2, 1, 0];
    v.current
      ..muted = true
      ..tracks.add(t);
    final l = Vault.from(v.encode()).current;
    expect(l.muted, true);
    expect(l.match(t.song)!.fingers['Am'], t.fingers['Am']);
    expect(l.match(sample('Other')), isNull);
    expect(pack([t.song]), isNot(contains('fingers')));
  });
  testWidgets('saving a newly titled song persists and returns cleanly', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = null);
    vault = Vault();
    await loadVault();
    Song? savedSong;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final result = await Navigator.push<Song>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        Editor(Song('', '', ''), 'new-song', 'Нова пісня'),
                  ),
                );
                if (result == null) return;
                savedSong = result;
                libraryData.tracks.add(Track(result));
                libraryData.drafts.remove('new-song');
                await commit();
              },
              child: const Text('Створити пісню'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Створити пісню'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Нова композиція');
    await tester.tap(find.text('Зберегти').last);
    await tester.pumpAndSettle();

    expect(savedSong?.title, 'Нова композиція');
    expect(libraryData.active.single.song.title, 'Нова композиція');
    expect(libraryData.drafts, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('combined text editor updates lyrics and chord layer', (
    tester,
  ) async {
    vault = Vault();
    await tester.pumpWidget(
      MaterialApp(
        theme: lunaTheme(Brightness.dark),
        home: Editor(
          Song('Тест', '[Am]Старий [C]текст', ''),
          'combined-editor',
          'Тест',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Текст з акордами'), findsNothing);
    await tester.ensureVisible(find.text('Загальний текст'));
    await tester.tap(find.text('Загальний текст'));
    await tester.pumpAndSettle();

    final combinedField = find.byKey(const ValueKey('song-combined-editor'));
    await tester.enterText(combinedField, '[Dm]Новий [G]рядок');
    await tester.pumpAndSettle();

    expect(find.text('Акордовий шар · 2'), findsOneWidget);
    await tester.ensureVisible(find.text('Текст пісні'));
    await tester.tap(find.text('Текст пісні'));
    await tester.pumpAndSettle();

    final lyricsField = find.byKey(const ValueKey('song-lyrics-editor'));
    expect(
      tester.widget<TextFormField>(lyricsField).controller!.text,
      'Новий рядок',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging a chord to the trash removes it', (tester) async {
    vault = Vault();
    await tester.pumpWidget(
      MaterialApp(
        theme: lunaTheme(Brightness.dark),
        home: Editor(
          Song('Тест', '[F#m]Вечір тихий', ''),
          'trash-chord',
          'Тест',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.textContaining('Акордовий шар'));
    await tester.tap(find.textContaining('Акордовий шар'));
    await tester.pumpAndSettle();
    final chord = find.byWidgetPredicate(
      (widget) => widget is LongPressDraggable<dynamic>,
    );
    await tester.ensureVisible(chord);
    final gesture = await tester.startGesture(tester.getCenter(chord));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    final trash = find.text('Видалити акорд');
    expect(trash, findsOneWidget);
    await gesture.moveTo(tester.getCenter(trash));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('Акордовий шар · 0'), findsOneWidget);
  });

  testWidgets('uses the first chord as the automatic key context', (
    tester,
  ) async {
    vault = Vault();
    await tester.pumpWidget(
      MaterialApp(
        theme: lunaTheme(Brightness.dark),
        home: Editor(
          Song('Тест', '[F#m]Вечір тихий', ''),
          'automatic-key',
          'Тест',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.textContaining('Акордовий шар'));
    await tester.tap(find.textContaining('Акордовий шар'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Вечір'));
    await tester.tap(find.text('Вечір'));
    await tester.pumpAndSettle();

    expect(find.text('F#m').last, findsOneWidget);
    expect(
      find.textContaining('Діатонічні акорди · F# мінор · за першим акордом'),
      findsOneWidget,
    );
  });

  for (final w in [320.0, 1360.0]) {
    testWidgets('edit by word and choose bass at $w', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(w, 690);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      vault = Vault();
      await tester.pumpWidget(
        MaterialApp(
          theme: lunaTheme(Brightness.dark),
          home: Editor(
            Song('Тест', '#Куплет\n[F#m]Вечір тихий', ''),
            'id',
            'Тест',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('Акордовий шар'));
      await tester.tap(find.textContaining('Акордовий шар'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('тихий'));
      final firstWordTop = tester.getTopLeft(find.text('Вечір')).dy;
      final secondWordTop = tester.getTopLeft(find.text('тихий')).dy;
      expect((firstWordTop - secondWordTop).abs(), lessThan(1));
      await tester.tap(find.text('тихий'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Інші акорди й бас'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Басова нота'), findsOneWidget);
      await tester.ensureVisible(find.textContaining('Басова нота'));
      await tester.tap(find.textContaining('Басова нота'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Авто'));
      expect(find.text('Авто'), findsOneWidget);
    });
  }
}
