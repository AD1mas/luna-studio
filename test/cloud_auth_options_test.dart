import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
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

  test('reports Firebase redirect errors with their stage and code', () {
    final error = AuthStartupException(
      'Google redirect result',
      FirebaseAuthException(
        code: 'network-request-failed',
        message: 'A network request failed.',
      ),
    );

    expect(authErrorDetails(error), contains('Етап: Google redirect result'));
    expect(authErrorDetails(error), contains('Код: network-request-failed'));
    expect(
      problem(authErrorCause(error)),
      'Перевір підключення до інтернету.',
    );
  });

  test(
    'reports non-Firebase startup failures without calling them network errors',
    () {
      final error = AuthStartupException(
        'Firebase initialization',
        const FormatException('Invalid Firebase config response'),
      );

      expect(authErrorDetails(error), contains('FormatException'));
      expect(
        authErrorDetails(error),
        contains('Invalid Firebase config response'),
      );
      expect(
        problem(authErrorCause(error)),
        contains('Не вдалося виконати запит'),
      );
    },
  );

  test('reports Firebase initialization timeout as its own stage', () {
    final error = AuthStartupException(
      'Firebase.initializeApp (20s)',
      TimeoutException('Future not completed', const Duration(seconds: 20)),
    );

    expect(
      authErrorDetails(error),
      contains('Етап: Firebase.initializeApp (20s)'),
    );
    expect(authErrorDetails(error), contains('TimeoutException'));
  });

  test('keeps the Firebase default authDomain when not overridden', () {
    final options = optionsFor(config);

    expect(options.authDomain, 'luna-studio-22a1d.firebaseapp.com');
  });
}
