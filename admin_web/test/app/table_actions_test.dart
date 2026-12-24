import 'package:flutter_test/flutter_test.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final customMenu in [false, true]) {
    testWidgets(
      'One action column opens its menu before acting: custom=$customMenu',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        TrinaGridStateManager? state;
        final opened = <int>[];
        final edited = <int>[];
        await tester.pumpWidget(
          ShadApp(
            home: Scaffold(
              body: KiteDataTable(
                paginate: false,
                rowActionTitle: 'Thao tác',
                rowActionTooltip: 'Xem chi tiết',
                rowActionIcon: LucideIcons.eye,
                onLoaded: (value) => state = value,
                onRowTap: opened.add,
                rowActionBuilder: customMenu
                    ? (index) => KiteMenu(
                        trigger: (_, open) => ShadIconButton.ghost(
                          icon: const Icon(LucideIcons.ellipsis),
                          onPressed: open,
                        ),
                        items: [
                          KiteMenuItem(
                            label: 'Chỉnh sửa',
                            icon: LucideIcons.pencil,
                            onPressed: () => edited.add(index),
                          ),
                        ],
                      )
                    : null,
                columns: [
                  TrinaColumn(
                    title: 'Tên',
                    field: 'name',
                    type: TrinaColumnType.text(),
                    readOnly: true,
                  ),
                ],
                rows: [
                  TrinaRow(cells: {'name': TrinaCell(value: 'SYNTHETIC row')}),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(state!.columns.map((column) => column.title), [
          'Tên',
          'Thao tác',
        ]);
        final actions = state!.columns.last;
        expect(actions.width, 112);
        expect(actions.enableSorting, isFalse);
        expect(actions.enableContextMenu, isFalse);
        expect(find.byIcon(LucideIcons.ellipsis), findsOneWidget);
        expect(find.byIcon(LucideIcons.eye), findsNothing);
        await tester.tap(find.byIcon(LucideIcons.ellipsis));
        await tester.pumpAndSettle();
        expect(opened, isEmpty);
        expect(edited, isEmpty);
        await tester.tap(find.text(customMenu ? 'Chỉnh sửa' : 'Xem chi tiết'));
        await tester.pumpAndSettle();
        expect(opened, customMenu ? isEmpty : [0]);
        expect(edited, customMenu ? [0] : isEmpty);
        expect(
          find.text(customMenu ? 'Chỉnh sửa' : 'Xem chi tiết'),
          findsNothing,
        );
        tester.view.physicalSize = const Size(1000, 900);
        await tester.pumpAndSettle();
        expect(
          actions.width,
          112,
          reason: 'Actions must not stretch with data columns',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
