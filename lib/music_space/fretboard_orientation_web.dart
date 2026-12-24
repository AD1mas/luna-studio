import 'dart:js_interop';

@JS('window.lunaEnterFretboardMode')
external JSPromise<JSBoolean> _enterFretboardMode();

@JS('window.lunaExitFretboardMode')
external JSPromise<JSAny?> _exitFretboardMode();

Future<bool> enterFretboardLandscape() async =>
    (await _enterFretboardMode().toDart).toDart;

Future<void> exitFretboardLandscape() async {
  await _exitFretboardMode().toDart;
}
