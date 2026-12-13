import 'dart:js_interop';

@JS('lunaInstall')
external JSFunction? get prompt;
bool installLuna() => (prompt?.callAsFunction() as JSBoolean?)?.toDart ?? false;
