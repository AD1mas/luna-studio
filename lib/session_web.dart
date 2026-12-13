import 'dart:js_interop';

@JS('lunaSessionChanged')
external JSFunction? get channel;
void changed() => channel?.callAsFunction();
