import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../domain/auth_repository.dart';

class GoogleTokens {
  const GoogleTokens({required this.idToken, required this.accessToken});
  final String idToken;
  final String accessToken;
}

abstract interface class GoogleTokenSource {
  Future<GoogleTokens> authenticate();
  Future<void> signOut();
}

/// Google SDK obtains credentials; only Supabase creates the app session.
class NativeGoogleSignIn implements GoogleTokenSource {
  NativeGoogleSignIn({required this.iosClientId, required this.webClientId});

  final String iosClientId;
  final String webClientId;
  Future<void>? _initialization;
  static const _scopes = ['email', 'profile'];

  @override
  Future<GoogleTokens> authenticate() async {
    if (!_validClientId(iosClientId) || !_validClientId(webClientId)) {
      throw const AuthFailure('Đăng nhập Google chưa được cấu hình đầy đủ.');
    }
    try {
      final google = GoogleSignIn.instance;
      await (_initialization ??= google.initialize(
        clientId: iosClientId,
        serverClientId: webClientId,
      ));
      final account = await google.authenticate(scopeHint: _scopes);
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthFailure(
          'Google chưa cấp thông tin xác thực. Bạn thử lại nhé.',
        );
      }
      final authorization =
          await account.authorizationClient.authorizationForScopes(_scopes) ??
          await account.authorizationClient.authorizeScopes(_scopes);
      if (authorization.accessToken.isEmpty) {
        throw const AuthFailure(
          'Google chưa cấp quyền đăng nhập. Bạn thử lại nhé.',
        );
      }
      return GoogleTokens(
        idToken: idToken,
        accessToken: authorization.accessToken,
      );
    } on GoogleSignInException catch (error) {
      if (kDebugMode) debugPrint('[auth] Google SDK: ${error.code.name}');
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthCancelled();
      }
      // SDK descriptions can contain provider details; show stable app copy.
      throw const AuthFailure(
        'Chưa đăng nhập được với Google. Vui lòng thử lại.',
      );
    }
  }

  @override
  Future<void> signOut() async {
    if (_initialization == null) return;
    await _initialization;
    await GoogleSignIn.instance.signOut();
  }

  static bool _validClientId(String value) =>
      RegExp(r'^[0-9]+-[A-Za-z0-9_-]+\.apps\.googleusercontent\.com$')
          .hasMatch(value);
}
