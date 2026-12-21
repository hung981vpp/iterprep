import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/admin_auth.dart';

abstract final class AdminCallback {
  static String redirect(Uri base) => '${base.origin}/auth/callback';

  /// Only normalize a consumed callback. Pending codes/errors belong to the SDK.
  static String? navigationTarget(Uri uri) {
    if ((uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.path != '/auth/callback' ||
        uri.hasQuery ||
        (uri.fragment.isNotEmpty && !uri.fragment.startsWith('/'))) {
      return null;
    }
    return '/#${uri.fragment.isEmpty ? '/frameworks' : uri.fragment}';
  }

  static bool accepts(Uri uri, Uri base) =>
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.origin == base.origin &&
      uri.path == '/auth/callback' &&
      (uri.queryParameters.containsKey('code') ||
          uri.queryParameters.keys.any((k) => k.startsWith('error')));
}

class SupabaseAdminAuth implements AdminAuth {
  SupabaseAdminAuth(this.client, this.redirectUrl);
  final SupabaseClient client;
  final String redirectUrl;
  @override
  String? get unavailableReason => null;
  @override
  AdminSession get current => AdminSession(
    userId: client.auth.currentSession?.user.id,
    email: client.auth.currentSession?.user.email,
  );
  @override
  Stream<AdminSession> watch() => Stream.multi((controller) {
    final sub = client.auth.onAuthStateChange.listen(
      (_) => controller.add(current),
      onError: (Object e, StackTrace s) => controller.add(
        AdminSession(
          userId: current.userId,
          email: current.email,
          message: 'Chưa hoàn tất đăng nhập. Vui lòng thử lại.',
        ),
      ),
    );
    controller.add(current);
    controller.onCancel = sub.cancel;
  });
  @override
  Future<String?> accessToken() async {
    var session = client.auth.currentSession;
    if (session?.isExpired ?? false) {
      session = (await client.auth.refreshSession()).session;
    }
    return session?.accessToken;
  }

  @override
  Future<void> signIn(LoginProvider provider) async {
    try {
      final launched = await client.auth.signInWithOAuth(
        provider == LoginProvider.google
            ? OAuthProvider.google
            : OAuthProvider.github,
        redirectTo: redirectUrl,
      );
      if (!launched) throw const AuthFailure('Chưa mở được trang đăng nhập.');
    } catch (_) {
      throw const AuthFailure('Chưa mở được đăng nhập. Vui lòng thử lại.');
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      throw const AuthFailure('Chưa đăng xuất được. Vui lòng thử lại.');
    }
  }
}

class UnavailableAdminAuth implements AdminAuth {
  const UnavailableAdminAuth([
    this.unavailableReason = 'Chưa có cấu hình đăng nhập cho Web quản trị.',
  ]);
  @override
  final String unavailableReason;
  @override
  AdminSession get current => const AdminSession();
  @override
  Stream<AdminSession> watch() => Stream.value(current);
  @override
  Future<String?> accessToken() async => null;
  @override
  Future<void> signIn(LoginProvider provider) async =>
      throw AuthFailure(unavailableReason);
  @override
  Future<void> signOut() async => throw AuthFailure(unavailableReason);
}
