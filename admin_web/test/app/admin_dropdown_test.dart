import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';
import 'package:iterprep_admin/shared/widgets/admin_widgets.dart';

import 'design_system_test.dart' show host;

const choices = {
  'ALL': 'Tất cả',
  'DRAFT': 'Bản nháp',
  'PUBLISHED': 'Đã công bố',
};

void main() {
  testWidgets(
    'Dropdown anchors to trigger, marks selection and returns the exact value once',
    (tester) async {
      var current = 'DRAFT';
      final selected = <String>[];
      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (context, update) => AdminDropdown(
              'Trạng thái: ${choices[current]}',
              value: current,
              choices: choices,
              onChanged: (v) {
                selected.add(v);
                update(() => current = v);
              },
            ),
          ),
        ),
      );
      final trigger = find.text('Trạng thái: Bản nháp');
      final before = tester.getRect(trigger);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      expect(find.byType(ShadDialog), findsNothing);
      expect(find.text('Hủy'), findsNothing);
      final option = find.widgetWithText(AdminChoiceOption, 'Bản nháp');
      final marks = tester.widgetList<Visibility>(
        find.descendant(of: option, matching: find.byType(Visibility)),
      );
      expect(marks.any((v) => v.visible), isTrue);
      expect(
        tester.getRect(find.text('Tất cả')).top,
        greaterThan(before.bottom),
      );
      await tester.tap(find.widgetWithText(AdminChoiceOption, 'Đã công bố'));
      await tester.pumpAndSettle();
      expect(selected, ['PUBLISHED']);
      expect(find.text('Trạng thái: Đã công bố'), findsOneWidget);
      expect(find.byType(AdminChoiceOption), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Form select fills its field and preserves exact selection', (
    tester,
  ) async {
    final selected = <String>[];
    await tester.pumpWidget(
      host(
        Center(
          child: SizedBox(
            width: 480,
            child: AdminDropdown(
              'Bản nháp',
              expand: true,
              value: 'DRAFT',
              choices: choices,
              onChanged: selected.add,
            ),
          ),
        ),
      ),
    );
    final select = find.byType(ShadSelect<String>);
    expect(tester.getSize(select).width, 480);
    await tester.tap(find.text('Bản nháp'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AdminChoiceOption, 'Đã công bố'));
    await tester.pumpAndSettle();
    expect(selected, ['PUBLISHED']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Escape and outside dismissal do not change the selected value', (
    tester,
  ) async {
    final selected = <String>[];
    await tester.pumpWidget(
      host(
        AdminDropdown(
          'Trạng thái: Tất cả',
          value: 'ALL',
          choices: choices,
          onChanged: selected.add,
        ),
      ),
    );
    await tester.tap(find.text('Trạng thái: Tất cả'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(AdminChoiceOption), findsNothing);
    await tester.tap(find.text('Trạng thái: Tất cả'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(700, 500));
    await tester.pumpAndSettle();
    expect(find.byType(AdminChoiceOption), findsNothing);
    expect(selected, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Disabled or empty dropdowns never open or dispatch', (
    tester,
  ) async {
    var count = 0;
    await tester.pumpWidget(
      host(
        Column(
          children: [
            const AdminDropdown(
              'Đang lưu',
              value: 'DRAFT',
              choices: choices,
              onChanged: null,
            ),
            AdminDropdown(
              'Chưa có kỹ năng',
              choices: const {},
              onChanged: (_) => count++,
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Đang lưu'), warnIfMissed: false);
    await tester.tap(find.text('Chưa có kỹ năng'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(AdminChoiceOption), findsNothing);
    expect(count, 0);
  });

  for (final size in [const Size(375, 540), const Size(1280, 900)]) {
    testWidgets(
      'Long dropdown scrolls within viewport at $size with large text',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        String? selected;
        await tester.pumpWidget(
          host(
            AdminDropdown(
              'Chọn kỹ năng',
              choices: {for (var i = 0; i < 50; i++) 'skill-$i': 'Kỹ năng $i'},
              onChanged: (v) => selected = v,
            ),
            scale: 1.8,
            reduceMotion: true,
          ),
        );
        await tester.tap(find.text('Chọn kỹ năng'));
        await tester.pumpAndSettle();
        final item = find.widgetWithText(AdminChoiceOption, 'Kỹ năng 49');
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        final bounds = tester.getRect(item);
        expect(bounds.top, greaterThanOrEqualTo(0));
        expect(bounds.bottom, lessThanOrEqualTo(size.height));
        expect(bounds.left, greaterThanOrEqualTo(0));
        expect(bounds.right, lessThanOrEqualTo(size.width));
        await tester.tap(item);
        await tester.pumpAndSettle();
        expect(selected, 'skill-49');
        expect(find.byType(AdminChoiceOption), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
