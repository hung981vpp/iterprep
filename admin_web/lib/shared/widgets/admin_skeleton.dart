import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';

enum AdminSkeletonLayout { table, cards, form, overview, detail, compact }

/// Layout placeholders only: no sample data, focus targets or interactive controls.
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
  const AdminSkeleton.detail({super.key, this.label = 'Đang tải…'})
    : layout = AdminSkeletonLayout.detail;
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
    duration: const Duration(milliseconds: 1500),
  );
  late final _opacity = Tween<double>(
    begin: .6,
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

  Widget _bone({double height = 12, double? width, bool circle = false}) {
    final colors = KiteColors.of(context);
    return FadeTransition(
      opacity: _opacity,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.mutedForeground.withValues(
              alpha: Theme.of(context).brightness == Brightness.dark ? .2 : .13,
            ),
            colors.card,
          ),
          borderRadius: BorderRadius.circular(circle ? height / 2 : 4),
        ),
      ),
    );
  }

  Widget _line({double fraction = 1, double height = 12}) => Align(
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: fraction,
      child: _bone(height: height),
    ),
  );

  Widget _stack(List<Widget> children, {double gap = KiteSpace.lg}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i != 0) SizedBox(height: gap),
        children[i],
      ],
    ],
  );

  Widget _table() => LayoutBuilder(
    builder: (context, box) {
      const headerHeight = 44.0, rowHeight = 46.0, actionWidth = 112.0;
      if (box.hasBoundedHeight && box.maxHeight < headerHeight + 2) {
        return const SizedBox.shrink();
      }
      final columns = box.maxWidth >= 850
          ? 5
          : box.maxWidth >= 500
          ? 3
          : 1;
      final rows = box.hasBoundedHeight
          ? ((box.maxHeight - 2 - headerHeight) / rowHeight).floor().clamp(
              0,
              10,
            )
          : 6;
      final colors = KiteColors.of(context);
      Widget row(int index) => Container(
        height: index == 0 ? headerHeight : rowHeight,
        decoration: BoxDecoration(
          color: index == 0 ? colors.muted.withValues(alpha: .4) : null,
          border: Border(bottom: BorderSide(color: colors.border)),
        ),
        child: Row(
          children: [
            for (var column = 0; column < columns; column++)
              Expanded(
                flex: column == 0 ? 2 : 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _line(
                    height: index == 0 ? 10 : 12,
                    fraction: index == 0
                        ? .42
                        : .5 + ((index + column) % 3) * .15,
                  ),
                ),
              ),
            SizedBox(
              key: ValueKey('skeleton-table-actions-$index'),
              width: actionWidth,
              child: Center(
                child: _bone(width: index == 0 ? 54 : 20, height: 10),
              ),
            ),
          ],
        ),
      );
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colors.card,
          border: Border.all(color: colors.border),
          borderRadius: KiteRadius.allMd,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [for (var i = 0; i <= rows; i++) row(i)],
        ),
      );
    },
  );

  Widget _card({bool stat = false}) => KiteCard(
    child: _stack([
      Row(
        children: [
          Expanded(child: _line(fraction: .5)),
          _bone(width: 28, height: 28, circle: true),
        ],
      ),
      _line(fraction: stat ? .24 : .86, height: stat ? 26 : 14),
      _line(fraction: stat ? .58 : .64, height: 10),
    ]),
  );

  Widget _field({bool multiline = false}) => _stack([
    _line(fraction: .28, height: 10),
    _line(height: multiline ? 88 : 36),
  ], gap: KiteSpace.sm);

  Widget _form() => KiteCard(
    child: _stack([
      _line(fraction: .32, height: 16),
      LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 680
            ? Row(
                children: [
                  Expanded(child: _field()),
                  const SizedBox(width: KiteSpace.xl),
                  Expanded(child: _field()),
                ],
              )
            : _stack([_field(), _field()]),
      ),
      _field(multiline: true),
      _field(),
      const SizedBox(height: KiteSpace.sm),
      Align(
        alignment: Alignment.centerRight,
        child: _bone(width: 112, height: 36),
      ),
    ], gap: KiteSpace.xl),
  );

  Widget _detail() => LayoutBuilder(
    builder: (context, box) {
      final content = KiteCard(
        child: _stack([
          _line(fraction: .36, height: 16),
          _line(),
          _line(fraction: .78),
          for (var i = 0; i < 4; i++)
            Container(
              padding: const EdgeInsets.all(KiteSpace.lg),
              decoration: BoxDecoration(
                border: Border.all(color: KiteColors.of(context).border),
                borderRadius: KiteRadius.allMd,
              ),
              child: _stack([
                _line(fraction: .86),
                _line(fraction: .62, height: 10),
              ], gap: KiteSpace.md),
            ),
        ]),
      );
      final aside = _stack([_card(), _card()]);
      return box.maxWidth >= 1000
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: content),
                const SizedBox(width: KiteSpace.xl),
                SizedBox(width: 320, child: aside),
              ],
            )
          : _stack([content, aside]);
    },
  );

  Widget _overview() => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth >= 1000
          ? 4
          : box.maxWidth >= 540
          ? 2
          : 1;
      final width = (box.maxWidth - (columns - 1) * KiteSpace.lg) / columns;
      Widget panel() => KiteCard(
        child: _stack([
          _line(fraction: .32, height: 16),
          const SizedBox(height: KiteSpace.xl),
          for (var i = 0; i < 4; i++)
            Row(
              children: [
                _bone(width: 28, height: 28, circle: true),
                const SizedBox(width: KiteSpace.md),
                Expanded(child: _line(fraction: .58)),
                _bone(width: 36, height: 12),
              ],
            ),
        ], gap: KiteSpace.xl),
      );
      return _stack([
        Wrap(
          spacing: KiteSpace.lg,
          runSpacing: KiteSpace.lg,
          children: [
            for (var i = 0; i < 4; i++)
              SizedBox(width: width, child: _card(stat: true)),
          ],
        ),
        if (box.maxWidth >= 900)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: panel()),
              const SizedBox(width: KiteSpace.xl),
              Expanded(flex: 2, child: panel()),
            ],
          )
        else
          _stack([panel(), panel()]),
      ], gap: KiteSpace.xl);
    },
  );

  Widget _body() => switch (widget.layout) {
    AdminSkeletonLayout.table => _table(),
    AdminSkeletonLayout.cards => _stack([for (var i = 0; i < 3; i++) _card()]),
    AdminSkeletonLayout.compact => _stack([
      _line(fraction: .48),
      _line(fraction: .82),
      _line(fraction: .64),
    ], gap: KiteSpace.md),
    AdminSkeletonLayout.form => _form(),
    AdminSkeletonLayout.detail => _detail(),
    AdminSkeletonLayout.overview => _overview(),
  };

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: widget.label,
    liveRegion: true,
    child: ExcludeSemantics(
      child: IgnorePointer(child: RepaintBoundary(child: _body())),
    ),
  );
}
