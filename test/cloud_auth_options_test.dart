import 'package:flutter_test/flutter_test.dart';

import '../lib/sync/cloud.dart';

void main() {
  const config = <String, dynamic>{
    'appId': '1:132608602194:web:abcdef123456',
    'apiKey': 'public-test-api-key',
    'messagingSenderId': '132608602194',
    'projectId': 'luna-studio-22a1d',
    'authDomain': 'luna-studio-22a1d.firebaseapp.com',
  };

  test('uses the hosting origin as authDomain when supplied', () {
    final options = optionsFor(
      config,
      hostingAuthDomain: 'luna-studio-22a1d.web.app',
    );

    expect(options.authDomain, 'luna-studio-22a1d.web.app');
    expect(options.projectId, 'luna-studio-22a1d');
  });

  test('keeps the Firebase default authDomain when not overridden', () {
    final options = optionsFor(config);

    expect(options.authDomain, 'luna-studio-22a1d.firebaseapp.com');
  });
}
