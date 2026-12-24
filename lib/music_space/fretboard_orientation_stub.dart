import 'dart:async';

import 'package:flutter/services.dart';

void _requestOrientations(List<DeviceOrientation> orientations) {
  try {
    unawaited(
      SystemChrome.setPreferredOrientations(orientations).catchError((_) {}),
    );
  } catch (_) {}
}

Future<bool> enterFretboardLandscape() {
  _requestOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  return Future<bool>.value(true);
}

Future<void> exitFretboardLandscape() {
  _requestOrientations(DeviceOrientation.values);
  return Future<void>.value();
}
