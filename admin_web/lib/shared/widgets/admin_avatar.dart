import 'package:flutter/widgets.dart';
import 'package:kite_ui/kite_ui.dart';

/// Display metadata only; never used to identify or authorize an account.
String? googleAvatarUrl(String? value) {
  if (value == null || value.length > 2048 || value.contains(RegExp(r'\s'))) {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasFragment ||
      !RegExp(r'^lh[0-9]+\.googleusercontent\.com$').hasMatch(uri.host) ||
      uri.path.length < 2) {
    return null;
  }
  return value;
}

class AdminAvatar extends StatelessWidget {
  const AdminAvatar({
    super.key,
    required this.id,
    required this.name,
    this.url,
    this.size = 28,
  });
  final String id, name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) => KiteAvatar(
    key: ValueKey((id, googleAvatarUrl(url))),
    name: name,
    src: googleAvatarUrl(url),
    size: size,
  );
}
