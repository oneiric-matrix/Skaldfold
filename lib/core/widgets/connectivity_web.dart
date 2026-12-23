import 'dart:js_interop';

@JS('skaldfoldConnectivity.isOnline')
external JSBoolean _isOnline();

@JS('skaldfoldConnectivity.subscribe')
external void _subscribe(JSFunction callback);

bool isBrowserOnline() => _isOnline().toDart;

void subscribeBrowserConnectivity(void Function(bool isOnline) onChange) {
  _subscribe(
    ((JSBoolean online) => onChange(online.toDart)).toJS,
  );
}
