import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../domain/auth_account.dart';
import '../domain/auth_repository.dart';
import 'native_google_sign_in.dart';

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(
    this._client, {
    required this.redirectUrl,
    this.nativeGoogle,
  });
  final SupabaseClient _client;
  final String redirectUrl;
  final GoogleTokenSource? nativeGoogle;
  @override
  String? get unavailableReason => null;
  @override
  String? get sessionUserId => _client.auth.currentSession?.user.id;
  @override
  Future<String?> accessToken() async {
    var session = _client.auth.currentSession;
    if (session == null) return null;
    if (session.isExpired) {
      session = (await _client.auth.refreshSession()).session;
    }
    return session?.accessToken;
  }

  @override
  AuthSnapshot get current {
    final session = _client.auth.currentSession;
    if (session == null || session.isExpired) return const AuthSnapshot();
    final user = session.user;
    final metadata = user.userMetadata;
    final name =
        metadata?['full_name'] ?? metadata?['name'] ?? metadata?['user_name'];
    // User-editable metadata is display-only, never authorization data.
    return AuthSnapshot(
      account: AuthAccount(
        id: user.id,
        email: user.email,
        displayName: name is String && name.trim().isNotEmpty
            ? name.trim()
            : null,
        avatarUrl: _googleAvatar(metadata),
      ),
    );
  }

  static String? _googleAvatar(Map<String, dynamic>? metadata) {
    for (final value in [metadata?['avatar_url'], metadata?['picture']]) {
      if (value is! String || value.length > 2048) continue;
      final url = Uri.tryParse(value);
      if (url != null &&
          url.scheme == 'https' &&
          url.userInfo.isEmpty &&
          RegExp(r'^lh[0-9]+\.googleusercontent\.com$').hasMatch(url.host)) {
        return value;
      }
    }
    return null;
  }

  @override
  Stream<AuthSnapshot> watch() => Stream.multi((controller) {
    final subscription = _client.auth.onAuthStateChange.listen(
      (state) {
        final snapshot = current;
        controller.add(
          AuthSnapshot(
            account: snapshot.account,
            message: snapshot.message,
            isNewSignIn:
                state.event == AuthChangeEvent.signedIn &&
                !state.fromBroadcast &&
                snapshot.account != null &&
                state.session?.accessToken ==
                    _client.auth.currentSession?.accessToken,
          ),
        );
      },
      onError: (Object error, StackTrace stack) => controller.add(
        AuthSnapshot(account: current.account, message: _message(error)),
      ),
    );
    controller.add(current);
    controller.onCancel = subscription.cancel;
  });
  @override
  Future<void> signIn(SignInProvider provider) async {
    try {
      final google = nativeGoogle;
      if (provider == SignInProvider.google && google != null) {
        final tokens = await google.authenticate();
        final response = await _client.auth.signInWithIdToken(
          provider: OAuthProvider.google,
          idToken: tokens.idToken,
          accessToken: tokens.accessToken,
        );
        if (response.session == null) {
          throw const AuthFailure(
            'Chưa tạo được phiên đăng nhập. Vui lòng thử lại.',
          );
        }
        return;
      }
      final launched = await _client.auth.signInWithOAuth(
        switch (provider) {
          SignInProvider.google => OAuthProvider.google,
          SignInProvider.github => OAuthProvider.github,
        },
        redirectTo: redirectUrl,
        authScreenLaunchMode: LaunchMode.externalApplication,
      );
      // Browser launch does not mean the user is authenticated.
      if (!launched) {
        throw const AuthFailure('Không mở được trình duyệt. Vui lòng thử lại.');
      }
    } on AuthCancelled {
      rethrow;
    } on AuthFailure {
      rethrow;
    } catch (error) {
      throw AuthFailure(_message(error));
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
      try {
        await nativeGoogle?.signOut();
      } catch (_) {
        // Supabase local sign-out is complete even if provider cache cleanup fails.
      }
    } catch (error) {
      throw AuthFailure(_message(error));
    }
  }

  static String _message(Object error) {
    if (kDebugMode && error is AuthException) {
      debugPrint('[auth] Supabase: ${error.code ?? 'auth_error'}');
    }
    if (error is AuthException && error.code == 'access_denied') {
      return 'Đăng nhập đã bị từ chối. Bạn có thể thử lại.';
    }
    return 'Chưa hoàn tất xác thực. Vui lòng kiểm tra kết nối và thử lại.';
  }
}
