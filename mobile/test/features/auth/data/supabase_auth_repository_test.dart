import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:iterprep/features/auth/data/auth_callback.dart';
import 'package:iterprep/features/auth/data/native_google_sign_in.dart';
import 'package:iterprep/features/auth/data/supabase_auth_repository.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';

class MemoryPkceStorage extends GotrueAsyncStorage {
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

class FakeGoogleTokens implements GoogleTokenSource {
  Object? failure;
  int attempts = 0;
  int signOuts = 0;
  @override
  Future<GoogleTokens> authenticate() async {
    attempts++;
    if (failure != null) throw failure!;
    return const GoogleTokens(
      idToken: 'fixture-google-id',
      accessToken: 'fixture-google-access',
    );
  }

  @override
  Future<void> signOut() async {
    signOuts++;
  }
}

String fixtureSession({bool expired = false, Map<String, dynamic>? metadata}) {
  final expires =
      DateTime.now()
          .add(Duration(hours: expired ? -1 : 1))
          .millisecondsSinceEpoch ~/
      1000;
  String encode(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final token =
      '${encode({'alg': 'HS256'})}.${encode({'exp': expires})}.fixture-signature';
  return jsonEncode({
    'access_token': token,
    'refresh_token': 'fixture-refresh',
    'token_type': 'bearer',
    'user': {
      'id': 'learner-1',
      'aud': 'authenticated',
      'email': 'learner@example.com',
      'created_at': '2026-12-08T00:00:00Z',
      'app_metadata': {},
      'user_metadata': metadata ?? {'name': 'Người học', 'role': 'admin'},
    },
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SupabaseClient client;
  late SupabaseAuthRepository repository;
  late MemoryPkceStorage storage;
  setUp(() {
    storage = MemoryPkceStorage();
    client = SupabaseClient(
      'https://fixture.supabase.co',
      'sb_publishable_fixture',
      authOptions: AuthClientOptions(
        autoRefreshToken: false,
        pkceAsyncStorage: storage,
      ),
    );
    repository = SupabaseAuthRepository(
      client,
      redirectUrl: AuthCallback.nativeUrl,
    );
  });
  tearDown(() => client.dispose());

  test(
    'Google avatar is display-only and requires the provider HTTPS host',
    () async {
      for (final sample in <String, String?>{
        'https://lh3.googleusercontent.com/a/photo=s96-c':
            'https://lh3.googleusercontent.com/a/photo=s96-c',
        'http://lh3.googleusercontent.com/a/photo': null,
        'https://lh3.googleusercontent.com.example.test/photo': null,
        'https://user@lh3.googleusercontent.com/photo': null,
      }.entries) {
        await client.auth.setInitialSession(
          fixtureSession(metadata: {'picture': sample.key}),
        );
        expect(repository.current.account?.avatarUrl, sample.value);
      }
    },
  );

  test('API token source refreshes an expired Supabase session without changing account identity', () async {
    var refreshes = 0;
    final refreshClient = SupabaseClient(
      'https://fixture.supabase.co',
      'sb_publishable_fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        expect(request.url.queryParameters['grant_type'], 'refresh_token');
        refreshes++;
        return http.Response(
          fixtureSession(),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(refreshClient.dispose);
    final source = SupabaseAuthRepository(
      refreshClient,
      redirectUrl: AuthCallback.nativeUrl,
    );
    final snapshots = <AuthSnapshot>[];
    final subscription = source.watch().listen(snapshots.add);
    addTearDown(subscription.cancel);
    expect(await source.accessToken(), isNull);
    await refreshClient.auth.setInitialSession(fixtureSession(expired: true));
    expect(source.current.account, isNull);
    expect(source.sessionUserId, 'learner-1');
    expect(await source.accessToken(), isNotEmpty);
    expect(source.current.account?.id, 'learner-1');
    expect(refreshes, 1);
    await Future<void>.delayed(Duration.zero);
    expect(snapshots.where((s) => s.isNewSignIn), isEmpty);
  });

  test(
    'Both providers launch a PKCE URL with only the registered redirect',
    () async {
      final launched = <Uri>[];
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'launch') {
          launched.add(Uri.parse((call.arguments as Map)['url'] as String));
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      for (final provider in SignInProvider.values) {
        await repository.signIn(provider);
        final url = launched.last;
        expect(url.host, 'fixture.supabase.co');
        expect(url.path, '/auth/v1/authorize');
        expect(url.queryParameters['provider'], provider.name);
        expect(url.queryParameters['redirect_to'], AuthCallback.nativeUrl);
        expect(url.queryParameters['code_challenge_method'], 's256');
        expect(url.queryParameters['code_challenge'], isNotEmpty);
        expect(url.queryParameters.containsKey('code_verifier'), isFalse);
        expect(repository.current.account, isNull);
      }
      expect(storage.values, isNotEmpty);
    },
  );

  test('Restored session exposes display data; expired tokens do not sign in the UI', () async {
    final snapshots = <AuthSnapshot>[];
    final subscription = repository.watch().listen(snapshots.add);
    addTearDown(subscription.cancel);
    await client.auth.setInitialSession(fixtureSession());
    await Future<void>.delayed(Duration.zero);
    expect(repository.current.account?.id, 'learner-1');
    expect(repository.current.account?.displayName, 'Người học');
    expect(snapshots.last.account?.email, 'learner@example.com');
    expect(snapshots.any((s) => s.isNewSignIn), isFalse);
    await client.auth.setInitialSession(fixtureSession(expired: true));
    await Future<void>.delayed(Duration.zero);
    expect(repository.current.account, isNull);
    expect(snapshots.last.account, isNull);
  });

  test('Native Google exchanges credentials for a Supabase session and signs out locally', () async {
    final google = FakeGoogleTokens();
    final requests = <http.Request>[];
    final nativeClient = SupabaseClient(
      'https://fixture.supabase.co',
      'sb_publishable_fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/logout')) return http.Response('', 204);
        expect(request.url.path, '/auth/v1/token');
        expect(request.url.queryParameters['grant_type'], 'id_token');
        final body = jsonDecode(request.body) as Map;
        expect(body['provider'], 'google');
        expect(body['id_token'], 'fixture-google-id');
        expect(body['access_token'], 'fixture-google-access');
        return http.Response(
          fixtureSession(),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(nativeClient.dispose);
    final native = SupabaseAuthRepository(
      nativeClient,
      redirectUrl: AuthCallback.nativeUrl,
      nativeGoogle: google,
    );
    final snapshots = <AuthSnapshot>[];
    final subscription = native.watch().listen(snapshots.add);
    addTearDown(subscription.cancel);
    expect(native.current.account, isNull);
    await native.signIn(SignInProvider.google);
    await Future<void>.delayed(Duration.zero);
    expect(snapshots.any((s) => s.isNewSignIn), isTrue);
    expect(google.attempts, 1);
    expect(native.current.account?.id, 'learner-1');
    expect(requests.length, 1);
    await native.signOut();
    expect(native.current.account, isNull);
    expect(google.signOuts, 1);
    expect(requests.last.url.queryParameters['scope'], 'local');
  });

  test('Cancel or rejected Google credentials never create a session; GitHub keeps PKCE', () async {
    final google = FakeGoogleTokens()..failure = const AuthCancelled();
    var exchanges = 0;
    final nativeClient = SupabaseClient(
      'https://fixture.supabase.co',
      'sb_publishable_fixture',
      authOptions: AuthClientOptions(
        autoRefreshToken: false,
        pkceAsyncStorage: MemoryPkceStorage(),
      ),
      httpClient: MockClient((request) async {
        exchanges++;
        return http.Response(
          jsonEncode({
            'error': 'invalid_grant',
            'error_description': 'fixture secret',
          }),
          400,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(nativeClient.dispose);
    final native = SupabaseAuthRepository(
      nativeClient,
      redirectUrl: AuthCallback.nativeUrl,
      nativeGoogle: google,
    );
    await expectLater(
      native.signIn(SignInProvider.google),
      throwsA(isA<AuthCancelled>()),
    );
    expect(exchanges, 0);
    google.failure = null;
    await expectLater(
      native.signIn(SignInProvider.google),
      throwsA(
        isA<AuthFailure>().having(
          (e) => e.message,
          'sanitized message',
          isNot(contains('fixture secret')),
        ),
      ),
    );
    expect(exchanges, 1);
    expect(native.current.account, isNull);

    final launched = <Uri>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') {
        launched.add(Uri.parse((call.arguments as Map)['url'] as String));
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await native.signIn(SignInProvider.github);
    expect(launched.single.queryParameters['provider'], 'github');
    expect(launched.single.queryParameters['code_challenge'], isNotEmpty);
    expect(google.attempts, 2);
  });

  test(
    'Missing native client configuration fails before calling Google SDK',
    () async {
      final google = NativeGoogleSignIn(iosClientId: '', webClientId: '');
      await expectLater(google.authenticate(), throwsA(isA<AuthFailure>()));
    },
  );
}
