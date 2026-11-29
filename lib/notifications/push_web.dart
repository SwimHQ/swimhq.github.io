import 'dart:js_interop';

/// Defined in web/push.js.
@JS('swimhqPush')
external _Push? get _push;

extension type _Push._(JSObject _) implements JSObject {
  external String status();
  external JSPromise<JSString?> current();
  external JSPromise<JSString?> turnOn(String publicKey);
  external JSPromise<JSString?> turnOff();
}

@JS('swimhqPushListener')
external set _listener(JSFunction? f);

String status() => _push?.status() ?? 'unsupported';

Future<String?> current() async => (await _push?.current().toDart)?.toDart;

Future<String?> turnOn(String publicKey) async {
  final push = _push;
  if (push == null) return null;
  return (await push.turnOn(publicKey).toDart)?.toDart;
}

Future<String?> turnOff() async => (await _push?.turnOff().toDart)?.toDart;

void listen(void Function() onMessage) {
  _listener = ((JSString _) => onMessage()).toJS;
}
