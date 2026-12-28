import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ai_elements/flutter_ai_elements.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/theme/app_theme.dart';
import 'package:iterprep/features/assistant/presentation/assistant_conversation.dart';
import 'package:iterprep/features/assistant/presentation/assistant_elements_theme.dart';

// Synthetic UI fixtures only. Never injected into AssistantScreen or app data.
const sampleText =
    '**Ví dụ giao diện**\n\nNội dung mẫu để xem cách trình bày.\n\n'
    '```python\nvalue = 1\nprint(value)\n```';
final source = SourcePart(
  url: Uri.https('example.test', '/sample'),
  title: 'Tài liệu mẫu',
);
final answer = AiMessage(
  id: 'sample-answer',
  role: AiRole.assistant,
  parts: [const TextPart(sampleText), source],
);
const captureKey = ValueKey('ai-elements-preview');

void main() {
  setUpAll(() async {
    for (final (family, path) in const [
      ('GoogleSans', 'assets/fonts/GoogleSans-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
    // Widget tests use Ahem for system fonts. Local previews can load an
    // installed mono face without redistributing it or changing app fonts.
    if (const bool.fromEnvironment('CAPTURE_ASSISTANT') && Platform.isWindows) {
      final file = File('${Platform.environment['WINDIR']}/Fonts/consola.ttf');
      if (await file.exists()) {
        await (FontLoader('monospace')..addFont(
              Future.value(ByteData.sublistView(await file.readAsBytes())),
            ))
            .load();
      }
    }
  });

  Future<void> mount(
    WidgetTester t, {
    required List<AiMessage> messages,
    bool dark = false,
    Size size = const Size(390, 844),
    double scale = 1,
    bool responding = false,
    String partialReply = '',
    bool disableAnimations = true,
    bool failed = false,
    VoidCallback? onRetry,
    ValueChanged<SourcePart>? onSourceTap,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      CupertinoApp(
        theme: appTheme(dark ? Brightness.dark : Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
            disableAnimations: disableAnimations,
          ),
          child: CupertinoPageScaffold(
            child: AssistantElementsTheme(
              child: Builder(
                builder: (context) => RepaintBoundary(
                  key: captureKey,
                  child: ColoredBox(
                    color: AppColors.resolve(context, AppColors.background),
                    child: AssistantConversation(
                      messages: messages,
                      responding: responding,
                      partialReply: partialReply,
                      failed: failed,
                      emptyState: const Text('Chưa có hội thoại'),
                      onRetry: onRetry,
                      onSourceTap: onSourceTap,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (responding && !disableAnimations) {
      // The thinking indicator keeps ticking while scroll animations settle.
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    } else {
      await t.pumpAndSettle();
    }
  }

  for (final dark in [false, true]) {
    testWidgets('waiting dots share the assistant bubble dark=$dark', (
      t,
    ) async {
      await mount(
        t,
        messages: const [],
        responding: true,
        dark: dark,
        size: const Size(320, 740),
        scale: 1.5,
      );
      final bubble = find.byType(AiMessageBubble);
      final loader = find.byType(AiLoader);
      expect(bubble, findsOneWidget);
      expect(find.descendant(of: bubble, matching: loader), findsOneWidget);
      expect(find.text('Trợ lý AI IterPrep'), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.sparkles), findsOneWidget);
      expect(t.widget<AiLoader>(loader).dotSize, 5);
      expect(find.byType(AiMessageActions), findsNothing);
      final waitingBounds = t.getRect(bubble);
      expect(waitingBounds.left, closeTo(46, 0.01));
      expect(waitingBounds.right, closeTo(274, 0.01));
      expect(t.takeException(), isNull);

      await mount(
        t,
        messages: const [],
        responding: true,
        partialReply: 'Nội dung trả lời thật',
        dark: dark,
        size: const Size(320, 740),
        scale: 1.5,
      );
      expect(find.byType(AiLoader), findsNothing);
      expect(find.byType(AiMessageBubble), findsOneWidget);
      expect(find.text('Trợ lý AI IterPrep'), findsOneWidget);
      expect(t.getRect(bubble).left, waitingBounds.left);
      expect(t.getRect(bubble).right, waitingBounds.right);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'assistant bubble renders real partial text immediately without copy actions',
    (t) async {
      await mount(
        t,
        messages: const [],
        responding: true,
        partialReply: '**Chào** bạn',
      );
      final bubble = t.widget<AiMessageBubble>(find.byType(AiMessageBubble));
      expect(bubble.message.status, AiMessageStatus.streaming);
      expect(bubble.message.text, '**Chào** bạn');
      expect(find.byType(AiResponse), findsOneWidget);
      expect(find.byType(AiAnimatedResponse), findsNothing);
      expect(find.byType(AiLoader), findsNothing);
      expect(find.byType(AiMessageActions), findsNothing);
      await mount(
        t,
        messages: const [],
        responding: true,
        partialReply: '**Chào** bạn, mình có thể giúp gì?',
      );
      expect(
        t.widget<AiMessageBubble>(find.byType(AiMessageBubble)).message.text,
        '**Chào** bạn, mình có thể giúp gì?',
      );
      expect(t.takeException(), isNull);
    },
  );

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'centered latest button scrolls to the end reduced=$reduceMotion',
      (t) async {
        final semantics = t.ensureSemantics();
        try {
          const buttonKey = ValueKey('assistant-scroll-latest');
          final button = find.byKey(buttonKey);
          await mount(t, messages: const []);
          expect(button, findsNothing);
          final history = [
            for (var i = 0; i < 16; i++)
              AiMessage(
                id: 'scroll-history-$i',
                role: i.isEven ? AiRole.user : AiRole.assistant,
                parts: [
                  TextPart(List.filled(3, 'Synthetic history $i.\n').join()),
                ],
              ),
          ];
          await mount(
            t,
            messages: history,
            dark: reduceMotion,
            size: const Size(320, 740),
            disableAnimations: reduceMotion,
          );
          final position = t
              .widget<AiConversationView>(find.byType(AiConversationView))
              .scrollController!
              .position;
          expect(position.extentAfter, lessThanOrEqualTo(1));
          expect(button, findsNothing);
          final viewport = t.getRect(find.byType(AiConversationView));
          position.jumpTo(0);
          await t.pumpAndSettle();
          expect(button, findsOneWidget);
          expect(
            find.bySemanticsLabel('Đến tin nhắn mới nhất'),
            findsOneWidget,
          );
          expect(t.getCenter(button).dx, closeTo(160, 0.01));
          expect(t.getSize(button).height, greaterThanOrEqualTo(48));
          expect(t.getRect(find.byType(AiConversationView)), viewport);
          expect(t.getTopLeft(button).dy, greaterThan(viewport.top));
          expect(t.getBottomRight(button).dy, lessThan(viewport.bottom));
          await t.tap(button);
          await t.pumpAndSettle();
          expect(position.extentAfter, lessThanOrEqualTo(1));
          expect(button, findsNothing);
          expect(t.getRect(find.byType(AiConversationView)), viewport);
          expect(t.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'new sends and replies reveal the bottom reduced=$reduceMotion',
      (t) async {
        final history = [
          for (var i = 0; i < 16; i++)
            AiMessage(
              id: 'history-$i',
              role: i.isEven ? AiRole.user : AiRole.assistant,
              parts: [
                TextPart(
                  List.filled(i % 4 + 1, 'Synthetic history $i.\n').join(),
                ),
              ],
            ),
        ];
        await mount(t, messages: history, disableAnimations: reduceMotion);
        ScrollPosition position() => t
            .widget<AiConversationView>(find.byType(AiConversationView))
            .scrollController!
            .position;
        expect(position().maxScrollExtent, greaterThan(0));
        position().jumpTo(0);
        await t.pumpAndSettle();
        // Rebuilding without a new turn must let people keep reading history.
        await mount(t, messages: [...history], disableAnimations: reduceMotion);
        expect(position().pixels, 0);
        final sent = [
          ...history,
          const AiMessage(
            id: 'new-user',
            role: AiRole.user,
            parts: [TextPart('Synthetic new question')],
          ),
        ];
        await mount(
          t,
          messages: sent,
          responding: true,
          disableAnimations: reduceMotion,
        );
        expect(position().extentAfter, lessThanOrEqualTo(1));
        expect(find.byKey(const ValueKey('new-user')), findsOneWidget);
        position().jumpTo(0);
        await t.pump();
        await mount(
          t,
          messages: [
            ...sent,
            AiMessage(
              id: 'new-reply',
              role: AiRole.assistant,
              parts: [
                TextPart(List.filled(40, 'Synthetic long reply.\n').join()),
              ],
            ),
          ],
          disableAnimations: reduceMotion,
        );
        expect(position().extentAfter, lessThanOrEqualTo(1));
        expect(find.byKey(const ValueKey('new-reply')), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  for (final dark in [false, true]) {
    for (final size in [
      const Size(320, 740),
      const Size(390, 844),
      const Size(844, 390),
      const Size(768, 1024),
    ]) {
      testWidgets('AI Elements rich response $size dark=$dark', (t) async {
        SourcePart? opened;
        await mount(
          t,
          messages: [answer],
          dark: dark,
          size: size,
          scale: size.width == 390 ? 1 : 2,
          onSourceTap: (s) => opened = s,
        );
        expect(find.byType(AiConversationView), findsOneWidget);
        expect(find.byType(AiMessageBubble), findsOneWidget);
        expect(find.byType(AiResponse), findsOneWidget);
        expect(find.byType(AiCodeBlock), findsOneWidget);
        expect(find.text('Nguồn tham khảo'), findsOneWidget);
        expect(
          t.widget<Text>(find.text('Nguồn tham khảo')).style!.color!.toARGB32(),
          (dark ? AppColors.muted.darkColor : AppColors.muted.color).toARGB32(),
        );
        await t.ensureVisible(find.text('Tài liệu mẫu'));
        await t.pumpAndSettle();
        await t.tap(find.text('Tài liệu mẫu'));
        expect(opened, same(source));
        expect(t.takeException(), isNull);
        if (size.width == 390 &&
            const bool.fromEnvironment('CAPTURE_ASSISTANT')) {
          await t.drag(find.byType(AiConversationView), const Offset(0, 1000));
          await t.pumpAndSettle();
          final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(captureKey),
          );
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final output = File(
              '../output/research/ai-elements/response-${dark ? 'dark' : 'light'}.png',
            );
            await output.parent.create(recursive: true);
            await output.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      });
    }
  }

  testWidgets(
    'copy sits directly beneath its bubble with an accessible target',
    (t) async {
      await mount(
        t,
        messages: const [
          AiMessage(
            id: 'compact',
            role: AiRole.assistant,
            parts: [TextPart('Synthetic short reply.')],
          ),
        ],
      );
      final surface = find
          .descendant(
            of: find.byType(AiMessageBubble),
            matching: find.byWidgetPredicate(
              (w) => w is Container && w.decoration is BoxDecoration,
            ),
          )
          .first;
      final copy = find.descendant(
        of: find.byType(AiMessageActions),
        matching: find.byTooltip('Sao chép'),
      );
      expect(
        t.getTopLeft(copy).dy - t.getBottomRight(surface).dy,
        inInclusiveRange(0, 4),
      );
      expect(
        (t.getBottomRight(copy) - t.getTopLeft(copy)).dy,
        greaterThanOrEqualTo(44),
      );
    },
  );

  testWidgets('copy uses the completed public text only', (t) async {
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await mount(t, messages: [answer]);
    final button = find.descendant(
      of: find.byType(AiMessageActions),
      matching: find.byTooltip('Sao chép'),
    );
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pump();
    expect(copied, sampleText);
    // FittedBox scales the library action's actual screen-space hit region.
    final hitSize = t.getBottomRight(button) - t.getTopLeft(button);
    expect(hitSize.dx, greaterThanOrEqualTo(44));
    expect(hitSize.dy, greaterThanOrEqualTo(44));
  });

  testWidgets('streaming has a loader, no final sources or response actions', (
    t,
  ) async {
    await mount(
      t,
      messages: [answer.copyWith(status: AiMessageStatus.streaming)],
      responding: true,
    );
    expect(find.byType(AiLoader), findsOneWidget);
    expect(find.byType(AiAnimatedResponse), findsNothing);
    expect(find.byType(AiResponse), findsOneWidget);
    expect(find.byType(AiSources), findsNothing);
    expect(find.byType(AiMessageActions), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('retry is only exposed when a callback exists', (t) async {
    await mount(t, messages: const [], failed: true);
    expect(find.text('Thử lại'), findsNothing);
    var retries = 0;
    await mount(t, messages: const [], failed: true, onRetry: () => retries++);
    await t.tap(find.text('Thử lại'));
    expect(retries, 1);
  });

  testWidgets('internal parts and non-web sources are not displayed', (
    t,
  ) async {
    await mount(
      t,
      messages: [
        const AiMessage(
          id: 'system',
          role: AiRole.system,
          parts: [TextPart('internal-system-fixture')],
        ),
        AiMessage(
          id: 'mixed',
          role: AiRole.assistant,
          parts: [
            const TextPart('Nội dung công khai'),
            const ReasoningPart('internal-part-fixture'),
            SourcePart(
              url: Uri.parse('javascript:alert(1)'),
              title: 'unsafe-source-fixture',
            ),
            source,
          ],
        ),
      ],
    );
    expect(find.text('internal-system-fixture'), findsNothing);
    expect(find.text('internal-part-fixture'), findsNothing);
    expect(find.text('unsafe-source-fixture'), findsNothing);
    expect(t.widget<AiSources>(find.byType(AiSources)).sources, [source]);
    expect(find.byType(AiReasoning), findsNothing);
    expect(find.byType(Image), findsNothing);
  });
}
