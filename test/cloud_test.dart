import 'package:flutter_test/flutter_test.dart';
import 'package:luna_studio/cloud.dart';
import 'package:luna_studio/book.dart';

void main() {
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
  test('song round trip without internal metadata', () {
    final demo = examples().first;
    expect(
      readSong({...demo.toJson(), 'rev': 1, 'updatedAt': null}).toJson(),
      demo.toJson(),
    );
    expect(
      () => readSong({...demo.toJson(), 'shift': 13}),
      throwsFormatException,
    );
  });
}
