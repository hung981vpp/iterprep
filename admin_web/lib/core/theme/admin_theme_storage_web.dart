import 'dart:js_interop';

const _themeKey = 'iterprep.admin.theme.v1';

@JS('globalThis.localStorage')
external _BrowserStorage get _storage;

extension type _BrowserStorage(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
}

@JS('document.documentElement')
external _ThemeRoot get _root;

extension type _ThemeRoot(JSObject _) implements JSObject {
  external void setAttribute(String name, String value);
}

String? readAdminTheme() => _storage.getItem(_themeKey);
void writeAdminTheme(String value) {
  try {
    _storage.setItem(_themeKey, value);
  } finally {
    _root.setAttribute('data-admin-theme', value);
  }
}
