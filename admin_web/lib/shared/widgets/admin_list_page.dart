import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Compact viewports keep the existing scrollable card layout.
bool useAdminListTable(BuildContext context) =>
    KiteBreak.isDesktop(context) &&
    MediaQuery.sizeOf(context).height >= 700 &&
    MediaQuery.textScalerOf(context).scale(14) <= 21;

/// Kite resource-list layout: toolbar, a bounded grid, and an optional footer.
class AdminListPage extends StatelessWidget {
  const AdminListPage({
    super.key,
    required this.toolbar,
    required this.child,
    this.footer,
    this.description,
    this.header = const [],
  });

  final List<Widget> toolbar, header;
  final Widget child;
  final Widget? footer;
  final String? description;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(KiteSpace.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in header) ...[
          item,
          const SizedBox(height: KiteSpace.md),
        ],
        Wrap(
          spacing: KiteSpace.md,
          runSpacing: KiteSpace.md,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ...toolbar,
            if (description != null)
              KiteTooltip(
                message: description!,
                child: Icon(
                  Icons.help_outline,
                  size: 18,
                  color: KiteColors.of(context).mutedForeground,
                ),
              ),
          ],
        ),
        const SizedBox(height: KiteSpace.lg),
        Expanded(child: child),
        if (footer != null) ...[const SizedBox(height: KiteSpace.md), footer!],
      ],
    ),
  );
}
