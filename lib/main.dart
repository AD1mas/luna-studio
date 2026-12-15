import 'package:flutter/material.dart';

import 'shared/appearance.dart';
import 'library/vault.dart';
import 'library/models.dart';
import 'notebooks/space.dart';
import 'studio/studio.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await loadVault();
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text(
              'Не вдалося відкрити сховище Luna. Не очищай дані. Закрий інші вкладки та онови сторінку.',
            ),
          ),
        ),
      ),
    );
    return;
  }
  await readAppearance();
  runApp(
    ValueListenableBuilder<ThemeMode>(
      valueListenable: appearance,
      builder: (_, mode, child) => ValueListenableBuilder<int>(
        valueListenable: session,
        builder: (_, n, child) => MaterialApp(
          key: ValueKey(n),
          debugShowCheckedModeBanner: false,
          title: 'Luna Studio',
          theme: lunaTheme(Brightness.light),
          darkTheme: lunaTheme(Brightness.dark),
          themeMode: mode,
          home: const Space(),
          routes: {
            '/music': (_) => const Studio(),
            for (final entry in sections.entries)
              '/${entry.key}': (_) => Notebook(entry.key),
          },
        ),
      ),
    ),
  );
}
