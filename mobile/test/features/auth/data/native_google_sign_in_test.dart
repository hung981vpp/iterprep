import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:iterprep/features/auth/data/native_google_sign_in.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';

class RecordingGooglePlatform extends GoogleSignInPlatform {
  InitParameters? configuration;
  Object? failure;
  List<String>? scopeHint;

  @override
  Future<void> init(InitParameters params) async => configuration = params;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    scopeHint = params.scopeHint;
    if (failure != null) throw failure!;
    return const AuthenticationResults(
      user: GoogleSignInUserData(id: 'fixture', email: 'fixture@example.com'),
      authenticationTokens: AuthenticationTokenData(
        idToken: 'fixture-id-token',
      ),
    );
  }

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async =>
      const ClientAuthorizationTokenData(accessToken: 'fixture-access-token');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const webId = '123-web.apps.googleusercontent.com';
  const iosId = '123-ios.apps.googleusercontent.com';
  late GoogleSignInPlatform original;
  late RecordingGooglePlatform platform;

  setUp(() {
    original = GoogleSignInPlatform.instance;
    platform = RecordingGooglePlatform();
    GoogleSignInPlatform.instance = platform;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() {
    GoogleSignInPlatform.instance = original;
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'Android gets tokens for the Web audience without an iOS client',
    () async {
      final source = NativeGoogleSignIn(iosClientId: '', webClientId: webId);
      final tokens = await source.authenticate();
      expect(platform.configuration?.clientId, isNull);
      expect(platform.configuration?.serverClientId, webId);
      expect(platform.scopeHint, ['email', 'profile']);
      expect(tokens.idToken, 'fixture-id-token');
      expect(tokens.accessToken, 'fixture-access-token');
    },
  );

  test('iOS keeps its native client and the same Web audience', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await NativeGoogleSignIn(
      iosClientId: iosId,
      webClientId: webId,
    ).authenticate();
    expect(platform.configuration?.clientId, iosId);
    expect(platform.configuration?.serverClientId, webId);
  });

  test(
    'Missing Web audience or iOS client fails before contacting the SDK',
    () async {
      await expectLater(
        NativeGoogleSignIn(iosClientId: iosId, webClientId: '').authenticate(),
        throwsA(isA<AuthFailure>()),
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await expectLater(
        NativeGoogleSignIn(iosClientId: '', webClientId: webId).authenticate(),
        throwsA(isA<AuthFailure>()),
      );
      expect(platform.configuration, isNull);
    },
  );

  test('Android cancellation does not return credentials', () async {
    platform.failure = const GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
    );
    await expectLater(
      NativeGoogleSignIn(iosClientId: '', webClientId: webId).authenticate(),
      throwsA(isA<AuthCancelled>()),
    );
  });
}
