import 'package:flutter/services.dart';

void _requestOrientations(List<DeviceOrientation> orientations) {
  try {
    SystemChrome.setPreferredOrientations(orientations).catchError((_) {});
  } catch (_) {}
}

Future<bool> enterFretboardLandscape() async {
  _requestOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  return true;
}

Future<void> exitFretboardLandscape() async {
  _requestOrientations(DeviceOrientation.values);
}
