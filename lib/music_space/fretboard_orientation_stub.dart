import 'package:flutter/services.dart';

Future<bool> enterFretboardLandscape() async {
  try {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> exitFretboardLandscape() async {
  try {
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  } catch (_) {}
}
