import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/assistant/presentation/assistant_screen.dart';
import 'package:iterprep/features/auth/auth.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:material_ui/material_ui.dart' as material;

import '../../support/fake_auth_repository.dart';

const captureKey = ValueKey('assistant-capture');

void main() {
  setUpAll(() async {
    await (FontLoader(
      'GoogleSans',
    )..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'))).load();
    await (FontLoader('BeVietnamPro')
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-SemiBold.ttf'))
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Bold.ttf')))
        .load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  Future<FakeAuthRepository> mount(
    WidgetTester t, {
    bool dark = false,
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final auth = FakeAuthRepository()..signedIn();
    final router = GoRouter(
      initialLocation: '/ai',
      routes: [
        GoRoute(path: '/ai', builder: (_, _) => const AssistantScreen()),
        GoRoute(path: '/learning', builder: (_, _) => const Text('Lộ trình')),
      ],
    );
    addTearDown(() async {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      router.dispose();
      await auth.dispose();
    });
    await t.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: CupertinoApp.router(
          theme: appTheme(dark ? Brightness.dark : Brightness.light),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
              padding: const EdgeInsets.only(top: 24, bottom: 104),
            ),
            child: RepaintBoundary(key: captureKey, child: child!),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return auth;
  }

  for (final dark in [false, true]) {
    for (final size in [
      const Size(390, 844),
      const Size(375, 667),
      const Size(320, 740),
      const Size(844, 390),
    ]) {
      testWidgets('chat layout $size dark=$dark', (t) async {
        await mount(
          t,
          dark: dark,
          size: size,
          scale: size.width == 390 ? 1 : 2,
        );
        expect(find.byType(Chat), findsOneWidget);
        expect(find.byType(Composer), findsOneWidget);
        expect(find.byType(CupertinoNavigationBar), findsNothing);
        expect(t.takeException(), isNull);
        final composer = t.getRect(
          find.byKey(const ValueKey('assistant-composer')),
        );
        expect(composer.bottom, lessThanOrEqualTo(size.height - 104));
        if (size.width == 390 &&
            const bool.fromEnvironment('CAPTURE_ASSISTANT')) {
          final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(captureKey),
          );
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File(
              '../output/research/assistant-chat-ui/assistant-${dark ? 'dark' : 'light'}.png',
            );
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      });
    }
  }

  testWidgets(
    'suggestions fill a private draft and sending remains unavailable',
    (t) async {
      await mount(t);
      await t.tap(find.text('Giải thích kiến thức'));
      await t.pumpAndSettle();
      final composer = t.widget<Composer>(find.byType(Composer));
      expect(composer.textEditingController!.text, contains('POST và PUT'));
      expect(composer.sendButtonDisabled, isTrue);
      final chat = t.widget<Chat>(find.byType(Chat));
      expect(chat.chatController.messages, isEmpty);
      expect(chat.onMessageSend, isNull);
      expect(find.byType(material.TextField), findsOneWidget);
      await t.enterText(find.byType(material.TextField), 'Nội dung đang soạn');
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(t.getRect(find.byType(Composer)).bottom, lessThanOrEqualTo(544));
      expect(composer.textEditingController!.text, 'Nội dung đang soạn');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('support suggestions and learning navigation work', (t) async {
    await mount(t);
    await t.tap(find.text('Chọn mục tiêu'));
    await t.pumpAndSettle();
    expect(
      t.widget<Composer>(find.byType(Composer)).textEditingController!.text,
      contains('mục tiêu nghề nghiệp'),
    );
    await t.ensureVisible(find.text('Lộ trình của tôi'));
    await t.tap(find.text('Lộ trình của tôi'));
    await t.pumpAndSettle();
    expect(find.text('Lộ trình'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('changing account clears the draft', (t) async {
    final auth = await mount(t);
    await t.enterText(find.byType(material.TextField), 'Nội dung riêng tư');
    auth.emit(const AuthSnapshot(account: AuthAccount(id: 'another-user')));
    await t.pumpAndSettle();
    expect(
      t.widget<Composer>(find.byType(Composer)).textEditingController!.text,
      isEmpty,
    );
    expect(t.widget<Chat>(find.byType(Chat)).chatController.messages, isEmpty);
    expect(t.takeException(), isNull);
  });
}
