import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:iterprep_admin/features/auth/data/supabase_admin_auth.dart';
import 'package:iterprep_admin/features/auth/domain/admin_auth.dart';

class MemoryPkce extends GotrueAsyncStorage {
  final values = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => values[key];
  @override
  Future<void> setItem({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    values.remove(key);
  }
}

String fixtureSession({bool expired = false}) {
  final expiry =
      DateTime.now()
          .add(Duration(hours: expired ? -1 : 1))
          .millisecondsSinceEpoch ~/
      1000;
  String encode(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return jsonEncode({
    'access_token':
        '${encode({'alg': 'HS256'})}.${encode({'exp': expiry})}.fixture',
    'refresh_token': 'fixture-refresh',
    'token_type': 'bearer',
    'expires_at': expiry,
    'user': {
      'id': 'user-1',
      'aud': 'authenticated',
      'email': 'fixture@example.test',
      'created_at': '2026-01-01T00:00:00Z',
    },
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Consumed local and production callbacks use the root hash route', () {
    for (final origin in [
      'http://localhost:8081',
      'https://admin.tracnghiem247.click',
    ]) {
      expect(
        AdminCallback.navigationTarget(Uri.parse('$origin/auth/callback')),
        '/#/frameworks',
      );
      expect(
        AdminCallback.navigationTarget(
          Uri.parse('$origin/auth/callback#/skills'),
        ),
        '/#/skills',
      );
    }
  });
  test('Pending PKCE codes, errors and token fragments are not consumed', () {
    for (final suffix in [
      '?code=synthetic',
      '?code=synthetic#/frameworks',
      '?error=access_denied&error_description=synthetic',
      '?other=value#/skills',
      '#access_token=synthetic',
    ]) {
      expect(
        AdminCallback.navigationTarget(
          Uri.parse('http://localhost:8081/auth/callback$suffix'),
        ),
        isNull,
      );
    }
  });
  test('Regular deep links and non-web callbacks remain unchanged', () {
    for (final url in [
      'http://localhost:8081/#/questions',
      'https://admin.tracnghiem247.click/frameworks',
      'http://localhost:8081/auth/callback/other#/skills',
      'click.hwungg.iterprep://login-callback',
    ]) {
      expect(AdminCallback.navigationTarget(Uri.parse(url)), isNull);
    }
  });
  test('Google/GitHub use PKCE with the admin callback and do not claim a browser launch is sign-in', () async {
    final storage = MemoryPkce();
    final client = SupabaseClient(
      'https://fixture.supabase.co',
      'sb_publishable_fixture',
      authOptions: AuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        autoRefreshToken: false,
        pkceAsyncStorage: storage,
      ),
    );
    addTearDown(client.dispose);
    final auth = SupabaseAdminAuth(
      client,
      'http://localhost:8081/auth/callback',
    );
    final urls = <Uri>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') {
        urls.add(Uri.parse((call.arguments as Map)['url'] as String));
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final provider in LoginProvider.values) {
      await auth.signIn(provider);
      expect(urls.last.queryParameters['provider'], provider.name);
      expect(
        urls.last.queryParameters['redirect_to'],
        'http://localhost:8081/auth/callback',
      );
      expect(urls.last.queryParameters['code_challenge_method'], 's256');
      expect(urls.last.queryParameters.containsKey('code_verifier'), isFalse);
      expect(auth.current.userId, isNull);
    }
    expect(storage.values, isNotEmpty);
  });

  test('Expired stored session refreshes before API and local logout clears the session', () async {
    var refreshes = 0;
    final client = SupabaseClient(
      'https://fixture.supabase.co',
      'sb_publishable_fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/logout')) {
          expect(request.url.queryParameters['scope'], 'local');
          return http.Response('', 204);
        }
        expect(request.url.queryParameters['grant_type'], 'refresh_token');
        refreshes++;
        return http.Response(
          fixtureSession(),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    final auth = SupabaseAdminAuth(
      client,
      'http://localhost:8081/auth/callback',
    );
    await client.auth.setInitialSession(fixtureSession(expired: true));
    expect(auth.current.userId, 'user-1');
    expect(await auth.accessToken(), isNotEmpty);
    expect(refreshes, 1);
    await auth.signOut();
    expect(auth.current.userId, isNull);
    expect(await auth.accessToken(), isNull);
  });
}
