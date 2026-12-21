import 'package:flutter/widgets.dart';
import 'package:kite_ui/kite_ui.dart';

/// A compact form row that stacks without squeezing labels or text at large scale.
class AdminFormGrid extends StatelessWidget {
  const AdminFormGrid({
    super.key,
    required this.children,
    this.maxColumns = 2,
    this.minColumnWidth = 300,
  });
  final List<Widget> children;
  final int maxColumns;
  final double minColumnWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = MediaQuery.textScalerOf(context).scale(14) > 19
          ? 1
          : ((constraints.maxWidth + KiteSpace.lg) /
                    (minColumnWidth + KiteSpace.lg))
                .floor()
                .clamp(1, maxColumns);
      final width =
          (constraints.maxWidth - KiteSpace.lg * (columns - 1)) / columns;
      return Wrap(
        spacing: KiteSpace.lg,
        runSpacing: 0,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}
