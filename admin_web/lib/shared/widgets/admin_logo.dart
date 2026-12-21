import 'package:flutter/widgets.dart';

/// The existing IterPrep artwork, restored from its pinned R2 manifest entry.
class AdminLogo extends StatelessWidget {
  const AdminLogo({super.key, this.size = 32});

  static const asset = '../mobile/assets/branding/app-logo-v1.png';
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .22),
    child: Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      // Retain source detail for fractional browser/device scaling. The shared
      // artwork is decoded once instead of separate tiny resized cache entries.
      excludeFromSemantics: true,
    ),
  );
}
