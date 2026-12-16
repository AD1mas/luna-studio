import 'dart:js_interop';

@JS('lunaRead')
external JSPromise<JSString> _read();
@JS('lunaWrite')
external JSPromise<JSBoolean> _write(JSString before, JSString after);
Future<String> readVault() async => (await _read().toDart).toDart;
Future<bool> writeVault(String before, String after) async =>
    (await _write(before.toJS, after.toJS).toDart).toDart;
