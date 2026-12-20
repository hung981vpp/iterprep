import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/shared/widgets/admin_scroll_view.dart';
import 'package:material_ui/material_ui.dart';

const content = ValueKey('scroll-content');

Future<void> mount(
  WidgetTester tester, {
  bool reduceMotion = false,
  Widget? child,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: SizedBox(
          width: 400,
          height: 300,
          child: AdminScrollView(
            child: child ?? const SizedBox(key: content, height: 2000),
          ),
        ),
      ),
    ),
  ),
);

ScrollPosition position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

Future<void> wheel(
  WidgetTester tester,
  double delta, {
  PointerDeviceKind kind = PointerDeviceKind.mouse,
}) => tester.sendEventToBinding(
  PointerScrollEvent(
    kind: kind,
    position: const Offset(100, 100),
    scrollDelta: Offset(0, delta),
  ),
);

void main() {
  testWidgets('Mouse wheel interpolates instead of jumping a whole notch', (
    tester,
  ) async {
    await mount(tester);
    await wheel(tester, 120);
    expect(position(tester).pixels, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(position(tester).pixels, inExclusiveRange(0, 120));
    await tester.pumpAndSettle();
    expect(position(tester).pixels, closeTo(120, .1));
  });

  testWidgets('Rapid notches accumulate and reversing responds immediately', (
    tester,
  ) async {
    await mount(tester);
    await wheel(tester, 120);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await wheel(tester, 120);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, closeTo(240, .1));
    await wheel(tester, 240);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    final beforeReverse = position(tester).pixels;
    await wheel(tester, -120);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, closeTo(beforeReverse - 120, .1));
  });

  testWidgets('Wheel targets stay bounded at both page edges', (tester) async {
    await mount(tester);
    await wheel(tester, 10000);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, position(tester).maxScrollExtent);
    await wheel(tester, -10000);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, position(tester).minScrollExtent);
  });

  testWidgets('Reduced motion keeps immediate native wheel behavior', (
    tester,
  ) async {
    await mount(tester, reduceMotion: true);
    await wheel(tester, 120);
    expect(position(tester).pixels, 120);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, 120);
  });

  testWidgets('Trackpad signals keep their native movement', (tester) async {
    await mount(tester);
    await wheel(tester, 25, kind: PointerDeviceKind.trackpad);
    expect(position(tester).pixels, 25);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, 25);
  });

  testWidgets('Nested scrollable owns its wheel without moving the page', (
    tester,
  ) async {
    final nested = ScrollController();
    addTearDown(nested.dispose);
    await mount(
      tester,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 200,
            child: SingleChildScrollView(
              controller: nested,
              child: const SizedBox(height: 1000),
            ),
          ),
          const SizedBox(height: 2000),
        ],
      ),
    );
    await wheel(tester, 120);
    await tester.pumpAndSettle();
    expect(nested.offset, 120);
    expect(position(tester).pixels, 0);
  });

  testWidgets('Touch drag and keyboard PageDown remain available', (
    tester,
  ) async {
    await mount(
      tester,
      child: const Focus(
        autofocus: true,
        child: SizedBox(key: content, height: 2000),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, greaterThan(0));
    final beforeDrag = position(tester).pixels;
    await tester.drag(find.byType(AdminScrollView), const Offset(0, -70));
    await tester.pumpAndSettle();
    expect(position(tester).pixels, greaterThan(beforeDrag));
  });

  testWidgets('Leaving during a wheel animation does not retain callbacks', (
    tester,
  ) async {
    await mount(tester);
    await wheel(tester, 120);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pointer down stops wheel inertia before the next interaction', (
    tester,
  ) async {
    await mount(tester);
    await wheel(tester, 240);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final gesture = await tester.startGesture(const Offset(100, 100));
    final stopped = position(tester).pixels;
    await tester.pumpAndSettle();
    expect(position(tester).pixels, stopped);
    await gesture.up();
    await wheel(tester, 120);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, closeTo(stopped + 120, .1));
  });
}
