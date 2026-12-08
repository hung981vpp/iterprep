import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracnghiem247/features/auth/data/secure_auth_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Session and PKCE storage stay isolated by project and clear independently',
    () async {
      final values = <String, String>{};
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final arguments = call.arguments as Map;
        final key = arguments['key'] as String;
        switch (call.method) {
          case 'write':
            values[key] = arguments['value'] as String;
            return null;
          case 'read':
            return values[key];
          case 'containsKey':
            return values.containsKey(key);
          case 'delete':
            values.remove(key);
            return null;
          default:
            throw UnsupportedError(call.method);
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const storage = FlutterSecureStorage();
      const session = SecureAuthStorage(
        storage,
        sessionKey: 'project-a.session',
      );
      const other = SecureAuthStorage(storage, sessionKey: 'project-b.session');
      const pkce = SecurePkceStorage(storage, prefix: 'project-a.pkce');
      await session.initialize();
      await session.persistSession('fixture-session');
      await pkce.setItem(key: 'verifier', value: 'fixture-verifier');
      expect(await session.hasAccessToken(), isTrue);
      expect(await other.hasAccessToken(), isFalse);
      expect(await session.accessToken(), 'fixture-session');
      await session.removePersistedSession();
      expect(await session.hasAccessToken(), isFalse);
      expect(await pkce.getItem(key: 'verifier'), 'fixture-verifier');
      await pkce.removeItem(key: 'verifier');
      expect(values, isEmpty);
    },
  );
}
