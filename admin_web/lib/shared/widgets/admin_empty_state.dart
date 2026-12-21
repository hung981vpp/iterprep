import 'package:flutter/widgets.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';

/// A persistent empty result, distinct from errors and transient notifications.
class AdminEmptyState extends StatelessWidget {
  const AdminEmptyState({
    super.key,
    required this.title,
    required this.description,
    this.actionLabel,
    this.onAction,
  });

  final String title, description;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = KiteColors.of(context);
    final t = KiteText.of(context);
    String hex(Color color) =>
        '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    final illustration =
        '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 164" fill="none">
  <ellipse cx="120" cy="148" rx="82" ry="7" fill="${hex(c.muted)}" opacity=".55"/>
  <circle cx="117" cy="79" r="68" fill="${hex(c.muted)}" opacity=".35"/>
  <rect x="62" y="24" width="100" height="115" rx="12" transform="rotate(-9 62 24)"
    fill="${hex(c.muted)}" stroke="${hex(c.border)}" stroke-width="1.5"/>
  <rect x="72" y="25" width="101" height="116" rx="12"
    fill="${hex(c.card)}" stroke="${hex(c.border)}" stroke-width="1.5"/>
  <rect x="88" y="43" width="25" height="25" rx="6" fill="${hex(c.muted)}"/>
  <path d="M95 55l4 4 7-8" stroke="${hex(c.mutedForeground)}" stroke-width="2"
    stroke-linecap="round" stroke-linejoin="round" opacity=".65"/>
  <path d="M88 82h60M88 94h44M88 106h35" stroke="${hex(c.mutedForeground)}"
    stroke-width="4" stroke-linecap="round" opacity=".24"/>
  <circle cx="164" cy="105" r="27" fill="${hex(c.card)}" stroke="${hex(c.border)}" stroke-width="2"/>
  <circle cx="164" cy="105" r="19" fill="${hex(c.muted)}" opacity=".65"/>
  <path d="M184 125l17 17" stroke="${hex(c.mutedForeground)}" stroke-width="9" stroke-linecap="round"/>
  <path d="M157 103h14M164 96v14" stroke="${hex(c.mutedForeground)}" stroke-width="2"
    stroke-linecap="round" opacity=".6"/>
  <path d="M43 60h10M48 55v10M188 47h8M192 43v8" stroke="${hex(c.mutedForeground)}"
    stroke-width="1.5" stroke-linecap="round" opacity=".4"/>
  <circle cx="51" cy="117" r="3" fill="${hex(c.mutedForeground)}" opacity=".3"/>
</svg>''';
    final content = Padding(
      padding: const EdgeInsets.all(KiteSpace.xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.string(
              illustration,
              key: const ValueKey('admin-empty-illustration'),
              width: 200,
              height: 137,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: KiteSpace.lg),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: t.large.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: KiteSpace.sm),
            Text(
              description,
              textAlign: TextAlign.center,
              style: t.muted.copyWith(height: 1.6),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: KiteSpace.xl),
              KiteButton.outline(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => Center(
        child: constraints.hasBoundedHeight
            ? SingleChildScrollView(primary: false, child: content)
            : content,
      ),
    );
  }
}
