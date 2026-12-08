import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Native storage; Web uses Supabase's browser storage instead.
class SecureAuthStorage extends LocalStorage {
  const SecureAuthStorage(this.storage, {required this.sessionKey});
  final FlutterSecureStorage storage;
  final String sessionKey;
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() => storage.containsKey(key: sessionKey);
  @override
  Future<String?> accessToken() => storage.read(key: sessionKey);
  @override
  Future<void> persistSession(String persistSessionString) =>
      storage.write(key: sessionKey, value: persistSessionString);
  @override
  Future<void> removePersistedSession() => storage.delete(key: sessionKey);
}

class SecurePkceStorage extends GotrueAsyncStorage {
  const SecurePkceStorage(this.storage, {required this.prefix});
  final FlutterSecureStorage storage;
  final String prefix;
  @override
  Future<String?> getItem({required String key}) =>
      storage.read(key: '$prefix.$key');
  @override
  Future<void> setItem({required String key, required String value}) =>
      storage.write(key: '$prefix.$key', value: value);
  @override
  Future<void> removeItem({required String key}) =>
      storage.delete(key: '$prefix.$key');
}
