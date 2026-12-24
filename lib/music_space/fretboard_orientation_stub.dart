import 'package:flutter/services.dart';

Future<bool> enterFretboardLandscape() async {
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  return true;
}

Future<void> exitFretboardLandscape() async {
  await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
}
