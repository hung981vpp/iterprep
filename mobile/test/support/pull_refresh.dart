import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pullRefresh(WidgetTester tester) async {
  final view = find.byType(CustomScrollView).first;
  final scroll = find
      .descendant(of: view, matching: find.byType(Scrollable))
      .first;
  tester.state<ScrollableState>(scroll).position.jumpTo(0);
  await tester.pump();
  await tester.drag(view, const Offset(0, 400));
  await tester.pumpAndSettle();
}
