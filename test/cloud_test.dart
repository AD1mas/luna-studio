import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/sync/cloud.dart';
import 'package:luna_studio/music/book.dart';
import 'package:luna_studio/music/music.dart';

void main() {
  testWidgets('login and registration on a narrow screen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Login())));
    expect(find.text('Увійти'), findsOneWidget);
    await tester.tap(find.text('Створити акаунт'));
    await tester.pumpAndSettle();
    expect(find.text('Зареєструватися'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test("search handles Ukrainian case and spaces", () {
    expect(matchesTitle("Місячна вправа", "  МІСЯЧ "), isTrue);
    expect(matchesTitle("Вальс", " "), isTrue);
    expect(matchesTitle("Вальс", "рок"), isFalse);
  });
  const cfg = {
    'projectId': project,
    'appId': '1:132608602194:web:abcd1234',
    'messagingSenderId': '132608602194',
    'authDomain': 'luna-studio-22a1d.firebaseapp.com',
    'apiKey': 'example',
  };
  test(
    'accept expected Hosting config',
    () => expect(optionsFor(cfg).projectId, project),
  );
  test('reject another project or unexpected auth domain', () {
    for (final k in ['projectId', 'appId', 'authDomain', 'messagingSenderId']) {
      expect(() => optionsFor({...cfg, k: 'other'}), throwsFormatException);
    }
  });
  test('missing Hosting ID requires a matching web app', () {
    final config = {...cfg}..remove('appId');
    expect(() => optionsFor(config, fallback: ''), throwsFormatException);
    expect(optionsFor(config, fallback: cfg['appId']!).appId, cfg['appId']);
    expect(
      () => optionsFor(config, fallback: '1:42:web:abc'),
      throwsFormatException,
    );
    expect(() => optionsFor({...cfg, 'apiKey': ''}), throwsFormatException);
  });
  test('song round trip preserves optional BPM, genre and key metadata', () {
    final demo = Song(
      'Хмарна пісня',
      '[Am]Текст',
      '',
      genre: 'rock',
      keyRoot: 9,
      keyMode: MusicalMode.minor,
    );
    final restored = readSong({
      ...demo.toJson(),
      'rev': 1,
      'updatedAt': Timestamp(42, 0),
    });
    expect(restored.toJson(), demo.toJson());
    expect(restored.bpm, isNull);
    expect(restored.genre, 'rock');
    expect(restored.keyRoot, 9);
    expect(restored.keyMode, MusicalMode.minor);
    expect(
      () => readSong({...demo.toJson(), 'shift': 13}),
      throwsFormatException,
    );
  });
}
