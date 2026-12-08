import 'package:flutter_test/flutter_test.dart';
import 'package:tracnghiem247/features/auth/data/auth_callback.dart';

void main() {
  final webBase = Uri.parse('http://localhost:8080/');
  test('Native callbacks require the registered scheme and host', () {
    bool accepts(String url) =>
        AuthCallback.accepts(Uri.parse(url), isWeb: false, webBase: webBase);
    expect(accepts('${AuthCallback.nativeUrl}?code=test-code'), isTrue);
    expect(accepts('${AuthCallback.nativeUrl}#error=access_denied'), isTrue);
    expect(accepts(AuthCallback.nativeUrl), isFalse);
    expect(accepts('${AuthCallback.nativeUrl}?access_token=fixture'), isFalse);
    expect(accepts('other.app://login-callback?code=x'), isFalse);
    expect(accepts('vn.tracnghiem247.app://other?code=x'), isFalse);
    expect(accepts('${AuthCallback.nativeUrl}/other?code=x'), isFalse);
  });
  test('Web callbacks require the same origin and callback path', () {
    bool accepts(String url) =>
        AuthCallback.accepts(Uri.parse(url), isWeb: true, webBase: webBase);
    expect(accepts('http://localhost:8080/auth/callback?code=x'), isTrue);
    expect(accepts('http://localhost:8080/auth/callback'), isFalse);
    expect(accepts('https://other.example/auth/callback?code=x'), isFalse);
    expect(accepts('http://localhost:8081/auth/callback?code=x'), isFalse);
    expect(accepts('http://localhost:8080/home?code=x'), isFalse);
    expect(accepts('vn.tracnghiem247.app://login-callback'), isFalse);
    expect(
      AuthCallback.redirectUrl(isWeb: true, webBase: webBase),
      'http://localhost:8080/auth/callback',
    );
  });
}
