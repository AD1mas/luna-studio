import 'dart:js_interop';

@JS('window.lunaEnterFretboardMode')
external JSPromise<JSBoolean> _enterFretboardMode();

@JS('window.lunaExitFretboardMode')
external JSPromise<JSAny?> _exitFretboardMode();

Future<bool> enterFretboardLandscape() async {
  try {
    return (await _enterFretboardMode().toDart).toDart;
  } catch (_) {
    return false;
  }
}

Future<void> exitFretboardLandscape() async {
  try {
    await _exitFretboardMode().toDart;
  } catch (_) {}
}
