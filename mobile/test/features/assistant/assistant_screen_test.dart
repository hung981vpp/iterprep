import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ai_elements/flutter_ai_elements.dart';
import 'package:iterprep/features/assistant/presentation/assistant_composer.dart';
import 'package:iterprep/features/assistant/presentation/assistant_conversation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/assistant/presentation/assistant_screen.dart';
import 'package:iterprep/features/assistant/assistant_providers.dart';
import 'package:iterprep/features/assistant/domain/assistant_repository.dart';
import 'package:iterprep/features/auth/auth.dart';
import 'package:iterprep/features/auth/auth_providers.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';

import '../../support/fake_auth_repository.dart';

const captureKey = ValueKey('assistant-capture');

class ChatFixture implements AssistantRepository {
  @override
  Stream<ChatUpdate> stream(
    String id,
    List<ChatMessage> messages, {
    Future<void>? cancelled,
  }) async* {
    final reply = await Future.any<String?>([
      send(id, messages),
      if (cancelled != null) cancelled.then<String?>((_) => null),
    ]);
    if (reply != null) yield ChatUpdate.complete(reply);
  }

  final ids = <String>[];
  Completer<String>? pending;
  @override
  Future<String> send(String id, List<ChatMessage> messages) {
    ids.add(id);
    return pending?.future ?? Future.value('SYNTHETIC answer');
  }
}

void main() {
  setUpAll(() async {
    await (FontLoader(
      'GoogleSans',
    )..addFont(rootBundle.load('assets/fonts/GoogleSans-Variable.ttf'))).load();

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
    bool disableAnimations = true,
    AssistantRepository? repository,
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
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          assistantRepositoryProvider.overrideWithValue(
            repository ?? ChatFixture(),
          ),
        ],
        child: CupertinoApp.router(
          theme: appTheme(dark ? Brightness.dark : Brightness.light),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: disableAnimations,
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

  testWidgets(
    'Sending shows only a user message until the real repository replies',
    (t) async {
      final repository = ChatFixture()..pending = Completer<String>();
      await mount(t, repository: repository);
      await t.enterText(find.byType(CupertinoTextField), 'SYNTHETIC question');
      await t.pump();
      final input = t.state<EditableTextState>(find.byType(EditableText));
      await t.tap(find.byIcon(CupertinoIcons.arrow_up_circle_fill));
      await t.pump();
      final waiting = t.widget<AssistantConversation>(
        find.byType(AssistantConversation),
      );
      expect(waiting.responding, isTrue);
      expect(waiting.messages.length, 1);
      expect(waiting.messages.single.role, AiRole.user);
      expect(
        t
            .widget<CupertinoTextField>(find.byType(CupertinoTextField))
            .controller!
            .text,
        isEmpty,
      );
      await t.enterText(
        find.byType(CupertinoTextField),
        'SYNTHETIC next draft',
      );
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(t.view.resetViewInsets);
      await t.pump();
      expect(
        t.state<EditableTextState>(find.byType(EditableText)),
        same(input),
      );
      repository.pending!.complete('SYNTHETIC actual repository answer');
      await t.pumpAndSettle();
      final done = t.widget<AssistantConversation>(
        find.byType(AssistantConversation),
      );
      expect(done.messages.last.text, 'SYNTHETIC actual repository answer');
      expect(done.responding, isFalse);
      expect(repository.ids.length, 1);
      expect(
        t
            .widget<CupertinoTextField>(find.byType(CupertinoTextField))
            .controller!
            .text,
        'SYNTHETIC next draft',
      );
    },
  );

  for (final alreadyFocused in [false, true]) {
    testWidgets('tapping input stops scrolling focused=$alreadyFocused', (
      t,
    ) async {
      final repository = ChatFixture()..pending = Completer<String>();
      await mount(t, repository: repository, disableAnimations: false);
      AssistantComposer composer() =>
          t.widget<AssistantComposer>(find.byType(AssistantComposer));
      ScrollPosition position() => t
          .widget<AiConversationView>(find.byType(AiConversationView))
          .scrollController!
          .position;
      composer().controller.text = 'SYNTHETIC first question';
      await t.pump();
      await t.tap(find.byIcon(CupertinoIcons.arrow_up_circle_fill));
      await t.pump();
      repository.pending!.complete(
        List.filled(50, 'SYNTHETIC long answer.\n').join(),
      );
      await t.pumpAndSettle();
      position().jumpTo(0);
      await t.pumpAndSettle();
      repository.pending = Completer<String>();
      if (alreadyFocused) {
        await t.tap(find.byType(CupertinoTextField));
        await t.pumpAndSettle();
      }
      composer().controller.text = 'SYNTHETIC next question';
      await t.pump();
      await t.tap(find.byIcon(CupertinoIcons.arrow_up_circle_fill));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(find.byType(CupertinoTextField));
      await t.pump();
      final readingOffset = position().pixels;
      t.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(t.view.resetViewInsets);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(composer().focusNode.hasFocus, isTrue);
      expect(position().pixels, closeTo(readingOffset, 1));
      await t.enterText(find.byType(CupertinoTextField), 'SYNTHETIC new draft');
      await t.pump(const Duration(milliseconds: 300));
      expect(position().pixels, closeTo(readingOffset, 1));
      repository.pending!.complete('SYNTHETIC next reply');
      await t.pumpAndSettle();
      expect(position().extentAfter, lessThanOrEqualTo(1));
      expect(composer().controller.text, 'SYNTHETIC new draft');
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('busy send becomes stop and preserves the next draft', (t) async {
    final repository = ChatFixture()..pending = Completer<String>();
    await mount(t, repository: repository);
    await t.enterText(find.byType(CupertinoTextField), 'Synthetic question');
    await t.pump();
    await t.tap(find.byIcon(CupertinoIcons.arrow_up_circle_fill));
    await t.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.stop_circle_fill), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.arrow_up_circle_fill), findsNothing);
    expect(find.byType(AiLoader), findsOneWidget);
    await t.enterText(find.byType(CupertinoTextField), 'Synthetic next draft');
    await t.tap(find.byIcon(CupertinoIcons.stop_circle_fill));
    await t.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.arrow_up_circle_fill), findsOneWidget);
    expect(find.byType(AiLoader), findsNothing);
    expect(find.text('Đã dừng trả lời'), findsOneWidget);
    expect(
      t
          .widget<AssistantComposer>(find.byType(AssistantComposer))
          .controller
          .text,
      'Synthetic next draft',
    );
    repository.pending!.complete('Late reply');
    await t.pumpAndSettle();
    expect(find.text('Late reply'), findsNothing);
  });

  testWidgets(
    'Logout discards a late private reply and clears the conversation',
    (t) async {
      final repository = ChatFixture()..pending = Completer<String>();
      final auth = await mount(t, repository: repository);
      await t.enterText(
        find.byType(CupertinoTextField),
        'SYNTHETIC private draft',
      );
      await t.pump();
      await t.tap(find.byIcon(CupertinoIcons.arrow_up_circle_fill));
      await t.pump();
      await auth.signOut();
      expect(repository.ids.length, 1);
      await t.pumpAndSettle();
      repository.pending!.complete('SYNTHETIC_PRIVATE_RESPONSE');
      await t.pumpAndSettle();
      expect(
        t
            .widget<AssistantConversation>(find.byType(AssistantConversation))
            .messages,
        isEmpty,
      );
      expect(
        t
            .widget<CupertinoTextField>(find.byType(CupertinoTextField))
            .controller!
            .text,
        isEmpty,
      );
      expect(t.takeException(), isNull);
    },
  );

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
        expect(find.byType(AssistantConversation), findsOneWidget);
        expect(find.byType(AssistantComposer), findsOneWidget);
        expect(find.byType(AiEmptyState), findsOneWidget);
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
              '../output/research/ai-elements/welcome-${dark ? 'dark' : 'light'}.png',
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
    'suggestions fill a private draft and enable sending for signed-in users',
    (t) async {
      await mount(t);
      await t.tap(find.text('Giải thích kiến thức'));
      await t.pumpAndSettle();
      final composer = t.widget<AssistantComposer>(
        find.byType(AssistantComposer),
      );
      expect(composer.controller.text, contains('POST và PUT'));
      expect(
        t
            .widget<CupertinoButton>(
              find.ancestor(
                of: find.byIcon(CupertinoIcons.arrow_up_circle_fill),
                matching: find.byType(CupertinoButton),
              ),
            )
            .onPressed,
        isNotNull,
      );
      final chat = t.widget<AssistantConversation>(
        find.byType(AssistantConversation),
      );
      expect(chat.messages, isEmpty);
      expect(find.byType(CupertinoTextField), findsOneWidget);
      await t.enterText(find.byType(CupertinoTextField), 'Nội dung đang soạn');
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      expect(
        t.getRect(find.byType(AssistantComposer)).bottom,
        lessThanOrEqualTo(544),
      );
      expect(composer.controller.text, 'Nội dung đang soạn');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('support suggestions fill the draft', (t) async {
    await mount(t);
    await t.tap(find.text('Chọn mục tiêu'));
    await t.pumpAndSettle();
    expect(
      t
          .widget<AssistantComposer>(find.byType(AssistantComposer))
          .controller
          .text,
      contains('mục tiêu nghề nghiệp'),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('changing account clears the draft', (t) async {
    final auth = await mount(t);
    await t.enterText(find.byType(CupertinoTextField), 'Nội dung riêng tư');
    auth.emit(const AuthSnapshot(account: AuthAccount(id: 'another-user')));
    await t.pumpAndSettle();
    expect(
      t
          .widget<AssistantComposer>(find.byType(AssistantComposer))
          .controller
          .text,
      isEmpty,
    );
    expect(
      t
          .widget<AssistantConversation>(find.byType(AssistantConversation))
          .messages,
      isEmpty,
    );
    expect(t.takeException(), isNull);
  });
}
