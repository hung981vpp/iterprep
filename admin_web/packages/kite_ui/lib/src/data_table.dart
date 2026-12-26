// SDK compatibility: upstream uses legacy Material through IterPrep's bridge.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:trina_grid/trina_grid.dart';

import '../shadcn.dart';
import 'display.dart';
import 'menu.dart';
import 'tokens.dart';

export 'package:trina_grid/trina_grid.dart'
    show
        TrinaColumn,
        TrinaColumnType,
        TrinaColumnTextAlign,
        TrinaRow,
        TrinaCell,
        TrinaGridStateManager;

/// The themed data grid.
///
/// Spike B found that `trina_grid` does **not** inherit the shadcn theme even
/// though it depends on `shadcn_ui`: it ships its own hamburger column
/// affordances, a bright-blue pagination footer that clashes with the slate
/// palette, and columns that leave a dead zone rather than filling the width.
///
/// This widget is where that is fixed, once, for every screen. It is also the
/// clearest argument for the wrapper layer existing at all — the theming has to
/// live somewhere, and this keeps it out of twenty-two feature files.
class KiteDataTable extends StatelessWidget {
  const KiteDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.onLoaded,
    this.onRowTap,
    this.rowActionBuilder,
    this.rowActionTitle = 'Actions',
    this.rowActionIcon = Icons.arrow_forward,
    this.rowActionTooltip = 'Open',
    this.pageSize = 25,
    this.paginate = true,
  });

  final List<TrinaColumn> columns;
  final List<TrinaRow<dynamic>> rows;
  final void Function(TrinaGridStateManager)? onLoaded;

  /// Opens the row from the default trailing menu.
  final void Function(int rowIdx)? onRowTap;

  /// Supplies an existing feature menu without adding another action column.
  final Widget Function(int rowIdx)? rowActionBuilder;
  final String rowActionTitle;
  final IconData rowActionIcon;
  final String rowActionTooltip;
  final int pageSize;
  final bool paginate;

  @override
  Widget build(BuildContext context) {
    final c = KiteColors.of(context);
    final t = KiteText.of(context);
    final hasActions = rowActionBuilder != null || onRowTap != null;

    return ClipRRect(
      borderRadius: KiteRadius.allMd,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: c.border),
          borderRadius: KiteRadius.allMd,
        ),
        child: TrinaGrid(
          columns: [
            ...columns,
            if (hasActions)
              TrinaColumn(
                title: rowActionTitle,
                field: '_actions',
                width: 112,
                minWidth: 112,
                suppressedAutoSize: true,
                readOnly: true,
                enableSorting: false,
                enableColumnDrag: false,
                enableContextMenu: false,
                enableDropToResize: false,
                textAlign: TrinaColumnTextAlign.center,
                titleTextAlign: TrinaColumnTextAlign.center,
                type: TrinaColumnType.text(),
                renderer: (ctx) => Center(
                  child:
                      rowActionBuilder?.call(ctx.rowIdx) ??
                      KiteMenu(
                        trigger: (context, open) => KiteTooltip(
                          message: rowActionTitle,
                          child: ShadIconButton.ghost(
                            icon: const Icon(LucideIcons.ellipsis, size: 16),
                            onPressed: open,
                          ),
                        ),
                        items: [
                          KiteMenuItem(
                            label: rowActionTooltip,
                            icon: rowActionIcon,
                            onPressed: () => onRowTap!(ctx.rowIdx),
                          ),
                        ],
                      ),
                ),
              ),
          ],
          rows: [
            for (final row in rows)
              if (!hasActions)
                row
              else
                TrinaRow(
                  cells: {
                    ...row.cells,
                    '_actions': TrinaCell(value: ''),
                  },
                ),
          ],
          onLoaded: (TrinaGridOnLoadedEvent e) {
            if (paginate) e.stateManager.setPageSize(pageSize, notify: false);
            onLoaded?.call(e.stateManager);
          },
          createFooter: paginate
              ? (TrinaGridStateManager sm) => TrinaPagination(sm)
              : null,
          configuration: TrinaGridConfiguration(
            columnSize: const TrinaGridColumnSizeConfig(
              // Fixes the dead zone: columns scale to fill available width.
              autoSizeMode: TrinaAutoSizeMode.scale,
            ),
            style: TrinaGridStyleConfig(
              // Surfaces
              gridBackgroundColor: c.card,
              rowColor: c.card,
              menuBackgroundColor: c.card,
              cellColorInEditState: c.card,
              cellColorInReadOnlyState: c.muted,

              // Borders — the grid draws its own frame, so suppress the outer
              // one and let the DecoratedBox above own the rounded edge.
              gridBorderColor: Colors.transparent,
              borderColor: c.border,
              activatedBorderColor: c.primary,
              inactivatedBorderColor: c.border,
              gridBorderRadius: KiteRadius.allMd,
              gridPopupBorderRadius: KiteRadius.allMd,
              enableGridBorderShadow: false,
              enableCellBorderVertical: false,

              // Selection and hover in the accent, not lightBlue.
              activatedColor: c.accent,
              rowHoveredColor: c.muted,
              enableRowHoverColor: true,
              columnActiveColor: c.primary,
              cellActiveColor: c.primary,

              // Iconography: `dehaze` is the hamburger Spike B flagged.
              iconColor: c.mutedForeground,
              disabledIconColor: c.border,
              columnContextIcon: Icons.more_horiz,
              iconSize: 16,

              // Type comes from the shadcn text theme so the grid matches the
              // rest of the page rather than defaulting to black Roboto.
              columnTextStyle: t.small.copyWith(
                color: c.mutedForeground,
                fontWeight: FontWeight.w600,
              ),
              cellTextStyle: t.p.copyWith(color: c.foreground, fontSize: 14),

              rowHeight: 46,
              columnHeight: 44,
            ),
          ),
        ),
      ),
    );
  }
}
