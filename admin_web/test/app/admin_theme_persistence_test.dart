import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:iterprep_admin/app/app.dart';
import 'package:iterprep_admin/core/theme/admin_theme.dart';
import 'package:iterprep_admin/core/theme/admin_theme_store.dart';

ProviderContainer scope(AdminThemeStore store) => ProviderContainer(
  overrides: [adminThemeStoreProvider.overrideWithValue(store)],
);

void main() {
  for (final (choice, serialized) in [
    (Brightness.light, 'light'),
    (Brightness.dark, 'dark'),
    (null, 'system'),
  ]) {
    test('Restores $serialized in a new app scope', () {
      String? saved;
      final store = AdminThemeStore(
        readValue: () => saved,
        writeValue: (v) => saved = v,
      );
      final first = scope(store);
      expect(first.read(adminBrightnessProvider), isNull);
      first.read(adminBrightnessProvider.notifier).set(choice);
      expect(saved, serialized);
      first.dispose();
      final restored = scope(store);
      addTearDown(restored.dispose);
      expect(restored.read(adminBrightnessProvider), choice);
    });
  }

  test('Unknown values use system appearance without changing stored data', () {
    var saved = 'unsupported';
    final container = scope(
      AdminThemeStore(readValue: () => saved, writeValue: (v) => saved = v),
    );
    addTearDown(container.dispose);
    expect(container.read(adminBrightnessProvider), isNull);
    expect(saved, 'unsupported');
  });

  test('Unavailable browser storage does not break the selector', () {
    final container = scope(
      AdminThemeStore(
        readValue: () => throw StateError('storage denied'),
        writeValue: (_) => throw StateError('storage full'),
      ),
    );
    addTearDown(container.dispose);
    expect(container.read(adminBrightnessProvider), isNull);
    container.read(adminBrightnessProvider.notifier).set(Brightness.dark);
    expect(container.read(adminBrightnessProvider), Brightness.dark);
  });

  testWidgets(
    'Selector survives app recreation and system mode follows the OS',
    (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      var saved = 'light';
      final store = AdminThemeStore(
        readValue: () => saved,
        writeValue: (v) => saved = v,
      );
      var container = scope(store);
      addTearDown(() => container.dispose());
      Future<void> mount() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const AdminApp(),
          ),
        );
        await tester.pumpAndSettle();
      }

      final selector = find.byKey(const ValueKey('admin-gate-theme-selector'));
      Color card() => KiteColors.of(tester.element(selector)).card;
      await mount();
      expect(container.read(adminBrightnessProvider), Brightness.light);
      expect(card(), AdminColors.paper.color);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      expect(saved, 'dark');
      expect(card(), AdminColors.paper.darkColor);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      container = scope(store);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AdminApp(),
        ),
      );
      // Restoration is synchronous on the first Flutter frame.
      expect(container.read(adminBrightnessProvider), Brightness.dark);
      await tester.pumpAndSettle();
      expect(card(), AdminColors.paper.darkColor);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      expect(saved, 'system');
      expect(container.read(adminBrightnessProvider), isNull);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(card(), AdminColors.paper.color);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(card(), AdminColors.paper.darkColor);
      expect(saved, 'system');
      expect(tester.takeException(), isNull);
    },
  );
}
