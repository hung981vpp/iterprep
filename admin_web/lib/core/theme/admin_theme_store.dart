import 'admin_theme_storage_stub.dart'
    if (dart.library.js_interop) 'admin_theme_storage_web.dart'
    as platform;

/// Only the Admin appearance preference; independent of authentication storage.
class AdminThemeStore {
  const AdminThemeStore({
    String? Function() readValue = platform.readAdminTheme,
    void Function(String) writeValue = platform.writeAdminTheme,
  }) : _read = readValue,
       _write = writeValue;

  final String? Function() _read;
  final void Function(String) _write;

  String? read() {
    try {
      return _read();
    } catch (_) {
      return null;
    }
  }

  void write(String value) {
    try {
      _write(value);
    } catch (_) {
      // A disabled/full browser store must not prevent changing appearance.
    }
  }
}
