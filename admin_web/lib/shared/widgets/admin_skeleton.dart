import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

enum AdminSkeletonLayout { table, cards, form, overview, compact }

/// Presentation-only placeholders. They never expose data or accept input.
class AdminSkeleton extends StatefulWidget {
  const AdminSkeleton({
    super.key,
    this.layout = AdminSkeletonLayout.form,
    this.label = 'Đang tải…',
  });
  const AdminSkeleton.table({super.key, this.label = 'Đang tải…'})
    : layout = AdminSkeletonLayout.table;
  const AdminSkeleton.cards({super.key, this.label = 'Đang tải…'})
    : layout = AdminSkeletonLayout.cards;
  const AdminSkeleton.compact({super.key, this.label = 'Đang tải…'})
    : layout = AdminSkeletonLayout.compact;

  final AdminSkeletonLayout layout;
  final String label;

  @override
  State<AdminSkeleton> createState() => _AdminSkeletonState();
}

class _AdminSkeletonState extends State<AdminSkeleton>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final _opacity = Tween<double>(
    begin: .5,
    end: 1,
  ).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    if (media.disableAnimations ||
        media.accessibleNavigation ||
        !TickerMode.valuesOf(context).enabled) {
      _pulse.stop();
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget _line({double fraction = 1, double height = 14}) => Align(
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: fraction,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: KiteColors.of(context).muted,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    ),
  );

  Widget _table() => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.hasBoundedHeight && constraints.maxHeight < 48) {
        return const SizedBox.shrink();
      }
      final columns = constraints.maxWidth >= 850
          ? 6
          : constraints.maxWidth >= 500
          ? 4
          : 2;
      final rows = constraints.hasBoundedHeight
          ? ((constraints.maxHeight / 48).floor() - 1).clamp(0, 8)
          : 6;
      Widget row(int index) => Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: KiteSpace.md),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: KiteColors.of(context).border),
          ),
        ),
        child: Row(
          children: [
            for (var column = 0; column < columns; column++)
              Expanded(
                flex: column == 0 ? 2 : 1,
                child: Padding(
                  padding: const EdgeInsets.only(right: KiteSpace.md),
                  child: _line(
                    fraction: index == 0
                        ? .55
                        : (column + index).isEven
                        ? .8
                        : .6,
                  ),
                ),
              ),
          ],
        ),
      );
      return ClipRect(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [for (var i = 0; i <= rows; i++) row(i)],
        ),
      );
    },
  );

  Widget _card({bool compact = false}) => KiteCard(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _line(fraction: .45, height: 18),
        const SizedBox(height: KiteSpace.lg),
        _line(),
        const SizedBox(height: KiteSpace.sm),
        _line(fraction: .72),
        if (!compact) ...[
          const SizedBox(height: KiteSpace.lg),
          _line(fraction: .3, height: 28),
        ],
      ],
    ),
  );

  Widget _body() => switch (widget.layout) {
    AdminSkeletonLayout.table => _table(),
    AdminSkeletonLayout.compact => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _line(fraction: .65, height: 18),
        const SizedBox(height: KiteSpace.md),
        _line(),
        const SizedBox(height: KiteSpace.sm),
        _line(fraction: .8),
      ],
    ),
    AdminSkeletonLayout.cards => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++) ...[
          _card(),
          const SizedBox(height: KiteSpace.lg),
        ],
      ],
    ),
    AdminSkeletonLayout.overview => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: KiteSpace.lg,
            runSpacing: KiteSpace.lg,
            children: [
              for (var i = 0; i < 4; i++)
                SizedBox(
                  width: constraints.maxWidth >= 800
                      ? (constraints.maxWidth - 3 * KiteSpace.lg) / 4
                      : constraints.maxWidth >= 450
                      ? (constraints.maxWidth - KiteSpace.lg) / 2
                      : constraints.maxWidth,
                  child: _card(compact: true),
                ),
            ],
          ),
        ),
        const SizedBox(height: KiteSpace.xl),
        _table(),
      ],
    ),
    AdminSkeletonLayout.form => KiteCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 4; i++) ...[
            _line(fraction: .25),
            const SizedBox(height: KiteSpace.sm),
            _line(height: i == 2 ? 80 : 40),
            if (i != 3) const SizedBox(height: KiteSpace.xl),
          ],
        ],
      ),
    ),
  };

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: widget.label,
    liveRegion: true,
    child: ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: FadeTransition(opacity: _opacity, child: _body()),
        ),
      ),
    ),
  );
}
