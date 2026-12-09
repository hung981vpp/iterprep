abstract final class AuthCallback {
  static const nativeUrl = 'click.hwungg.iterprep://login-callback';
  static const webPath = '/auth/callback';
  static bool accepts(Uri uri, {required bool isWeb, required Uri webBase}) {
    // A reload of the already completed callback must not exchange a code again.
    // This app only uses PKCE, so do not accept implicit access-token callbacks.
    try {
      final parameters = {
        ...uri.queryParameters,
        ...Uri.splitQueryString(uri.fragment),
      };
      if (![
        'code',
        'error',
        'error_code',
        'error_description',
      ].any(parameters.containsKey)) {
        return false;
      }
    } on FormatException {
      return false;
    }
    if (isWeb) {
      return (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.origin == webBase.origin &&
          uri.path == webPath;
    }
    return uri.scheme == 'click.hwungg.iterprep' &&
        uri.host == 'login-callback' &&
        (uri.path.isEmpty || uri.path == '/');
  }

  static String redirectUrl({required bool isWeb, required Uri webBase}) =>
      isWeb ? '${webBase.origin}$webPath' : nativeUrl;
}
