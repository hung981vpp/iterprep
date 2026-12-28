import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/pull_refresh.dart';

import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/shared/widgets/widgets.dart';

void main() {
  testWidgets('native refresh performs only the explicit refresh gesture', (
    t,
  ) async {
    var reads = 0;
    await t.pumpWidget(
      CupertinoApp(
        home: AppPage(
          title: 'Lộ trình học',
          compact: true,
          onRefresh: () async {
            reads++;
          },
          children: const [Text('Nội dung đã tải')],
        ),
      ),
    );
    expect(reads, 0);
    await pullRefresh(t);
    expect(reads, 1);
  });

  for (final dark in [false, true]) {
    testWidgets('compact back remains legible dark=$dark', (t) async {
      await t.pumpWidget(
        CupertinoApp(
          theme: appTheme(dark ? Brightness.dark : Brightness.light),
          home: const AppPage(
            title: 'Luyện tập',
            compact: true,
            back: true,
            children: [],
          ),
        ),
      );
      final back = t.widget<CupertinoNavigationBarBackButton>(
        find.byType(CupertinoNavigationBarBackButton),
      );
      final background = CupertinoDynamicColor.resolve(
        AppColors.background,
        t.element(find.byType(AppPage)),
      );
      final luminances = [
        back.color!.computeLuminance(),
        background.computeLuminance(),
      ]..sort();
      expect(
        (luminances.last + .05) / (luminances.first + .05),
        greaterThan(4.5),
      );
      expect(t.takeException(), isNull);
    });
    for (final size in [const Size(320, 740), const Size(844, 390)]) {
      testWidgets('compact action is visible at $size dark=$dark', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        var sent = 0;
        await t.pumpWidget(
          CupertinoApp(
            theme: appTheme(dark ? Brightness.dark : Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: AppPage(
              title: 'Đánh giá',
              compact: true,
              children: [
                const Text('Câu hỏi đang phát hành'),
                ActionButton('Gửi câu trả lời', onPressed: () => sent++),
              ],
            ),
          ),
        );
        expect(find.byType(CupertinoNavigationBar), findsNothing);
        expect(find.text('Đánh giá'), findsNothing);
        expect(find.text('IterPrep'), findsNothing);
        expect(
          t.getBottomRight(find.text('Gửi câu trả lời')).dy,
          lessThan(size.height),
        );
        await t.tap(find.text('Gửi câu trả lời'));
        expect(sent, 1);
        expect(t.takeException(), isNull);
      });
    }
  }
}
