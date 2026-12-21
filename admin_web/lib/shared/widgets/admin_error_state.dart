import 'package:flutter/widgets.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';

/// Persistent load failure: the original safe message and explicit retry remain.
class AdminErrorState extends StatelessWidget {
  const AdminErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.title,
  });

  final String message;
  final String? title;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = KiteColors.of(context);
    final t = KiteText.of(context);
    String hex(Color color) =>
        '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    final illustration =
        '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 160" fill="none">
  <ellipse cx="120" cy="144" rx="72" ry="6" fill="${hex(c.muted)}" opacity=".55"/>
  <circle cx="120" cy="76" r="62" fill="${hex(c.muted)}" opacity=".45"/>
  <rect x="57" y="28" width="126" height="91" rx="12" fill="${hex(c.card)}" stroke="${hex(c.border)}" stroke-width="2"/>
  <path d="M58 48h124" stroke="${hex(c.border)}" stroke-width="2"/>
  <circle cx="70" cy="38" r="2.5" fill="${hex(c.mutedForeground)}" opacity=".5"/>
  <circle cx="80" cy="38" r="2.5" fill="${hex(c.mutedForeground)}" opacity=".3"/>
  <circle cx="90" cy="38" r="2.5" fill="${hex(c.mutedForeground)}" opacity=".2"/>
  <path d="M94 74c14-13 38-13 52 0M103 85c9-8 25-8 34 0" stroke="${hex(c.mutedForeground)}" stroke-width="3" stroke-linecap="round" opacity=".65"/>
  <circle cx="120" cy="96" r="3" fill="${hex(c.mutedForeground)}"/>
  <path d="M94 104l53-46" stroke="${hex(c.card)}" stroke-width="8" stroke-linecap="round"/>
  <path d="M94 104l53-46" stroke="${hex(c.mutedForeground)}" stroke-width="2.5" stroke-linecap="round"/>
  <circle cx="178" cy="116" r="20" fill="${hex(c.card)}" stroke="${hex(c.border)}" stroke-width="2"/>
  <path d="M185 111a8 8 0 1 0 1 8M185 106v6h-6" stroke="${hex(c.mutedForeground)}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M40 73h8M44 69v8M191 39h8M195 35v8" stroke="${hex(c.mutedForeground)}" stroke-width="1.5" opacity=".35" stroke-linecap="round"/>
</svg>''';
    final content = Padding(
      padding: const EdgeInsets.all(KiteSpace.xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.string(
              illustration,
              key: const ValueKey('admin-error-illustration'),
              width: 180,
              height: 120,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: KiteSpace.lg),
            Semantics(
              header: true,
              child: Text(
                title ?? 'Chưa tải được dữ liệu',
                textAlign: TextAlign.center,
                style: t.large.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: KiteSpace.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: t.muted.copyWith(height: 1.6),
              ),
            ),
            const SizedBox(height: KiteSpace.xl),
            KiteButton.outline(
              onPressed: onRetry,
              leading: const Icon(LucideIcons.rotateCw, size: 15),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.hasBoundedHeight
          ? Center(child: SingleChildScrollView(primary: false, child: content))
          : ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 320),
              child: Center(child: content),
            ),
    );
  }
}
