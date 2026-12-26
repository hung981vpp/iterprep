import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart' as chat;
import 'package:flutter_chat_ui/flutter_chat_ui.dart' as chat_ui;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' as material;

import '../../../core/theme/app_theme.dart';
import '../../auth/auth_providers.dart';
import 'assistant_welcome.dart';

class AssistantScreen extends ConsumerWidget {
  const AssistantScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId =
        ref.watch(authSessionProvider).asData?.value.account?.id ??
        ref.watch(authRepositoryProvider).current.account?.id;
    return _AssistantChat(key: ValueKey(userId), userId: userId);
  }
}

class _AssistantChat extends StatefulWidget {
  const _AssistantChat({super.key, required this.userId});
  final String? userId;

  @override
  State<_AssistantChat> createState() => _AssistantChatState();
}

class _AssistantChatState extends State<_AssistantChat> {
  // UI-only state: no persistence, generated replies, or provider invocation.
  final _messages = chat.InMemoryChatController();
  final _draft = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _messages.dispose();
    _draft.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _suggest(String text) {
    _draft.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final background = AppColors.resolve(context, AppColors.background);
    final surface = AppColors.resolve(context, AppColors.surface);
    final primary = AppColors.resolve(context, AppColors.interactivePrimary);
    final ink = AppColors.resolve(context, AppColors.ink);
    final muted = AppColors.resolve(context, AppColors.muted);
    final line = AppColors.resolve(context, AppColors.line);
    final brightness = CupertinoTheme.brightnessOf(context);
    final motion = AppMotion.resolve(context, AppMotion.regular);
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardVisible = keyboardHeight > 0;
    final compactComposer =
        keyboardVisible &&
        MediaQuery.sizeOf(context).height - keyboardHeight < 300;
    final theme = chat.ChatTheme(
      colors: chat.ChatColors(
        primary: primary,
        onPrimary: AppColors.resolve(context, AppColors.onInteractivePrimary),
        surface: background,
        onSurface: ink,
        surfaceContainer: surface,
        surfaceContainerLow: background,
        surfaceContainerHigh: AppColors.resolve(context, AppColors.tint),
      ),
      typography: chat.ChatTypography(
        bodyLarge: AppTypography.body(context),
        bodyMedium: AppTypography.body(context),
        bodySmall: AppTypography.caption(context),
        labelLarge: AppTypography.bodyStrong(context),
        labelMedium: AppTypography.caption(context),
        labelSmall: AppTypography.caption(context),
      ),
      shape: BorderRadius.circular(AppRadius.card),
    );

    return CupertinoPageScaffold(
      child: SafeArea(
        child: Semantics(
          container: true,
          label: 'Trợ lý IterPrep',
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              // Flyer Chat uses Material internally. Keep its localization and
              // theme inside this feature; the application stays Cupertino.
              child: Localizations.override(
                context: context,
                delegates: const [
                  material.GlobalMaterialLocalizations.delegate,
                ],
                child: material.Theme(
                  data: material.ThemeData(
                    brightness: brightness,
                    fontFamily: AppTypography.family,
                    inputDecorationTheme: material.InputDecorationThemeData(
                      enabledBorder: material.OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: line),
                      ),
                      focusedBorder: material.OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(color: primary),
                      ),
                    ),
                    colorScheme: material.ColorScheme.fromSeed(
                      seedColor: primary,
                      brightness: brightness,
                      primary: primary,
                      surface: surface,
                      onSurface: ink,
                    ),
                  ),
                  child: material.Material(
                    color: background,
                    child: Actions(
                      actions: <Type, Action<Intent>>{
                        EditableTextTapOutsideIntent:
                            CallbackAction<EditableTextTapOutsideIntent>(
                              onInvoke: (intent) {
                                intent.focusNode.unfocus();
                                return null;
                              },
                            ),
                      },
                      child: chat_ui.Chat(
                        currentUserId: widget.userId ?? 'signed-out',
                        resolveUser: (id) async =>
                            chat.User(id: id, name: 'Bạn'),
                        chatController: _messages,
                        theme: theme,
                        builders: chat.Builders(
                          // The library's sliver list measures the composer so
                          // suggestions remain reachable with large text/keyboard.
                          emptyChatListBuilder: (_) => const SizedBox.shrink(),
                          chatAnimatedListBuilder: (context, itemBuilder) =>
                              chat_ui.ChatAnimatedList(
                                itemBuilder: itemBuilder,
                                handleSafeArea: false,
                                initialScrollToEndMode:
                                    chat_ui.InitialScrollToEndMode.none,
                                insertAnimationDuration: motion,
                                removeAnimationDuration: motion,
                                scrollToEndAnimationDuration: motion,
                                topPadding: 0,
                                topSliver: SliverToBoxAdapter(
                                  child: AssistantWelcome(
                                    onSuggestion: _suggest,
                                  ),
                                ),
                              ),
                          composerBuilder: (_) => chat_ui.Composer(
                            key: const ValueKey('assistant-composer'),
                            textEditingController: _draft,
                            focusNode: _focus,
                            left: 16,
                            right: 16,
                            bottom: 4,
                            sigmaX: 0,
                            sigmaY: 0,
                            handleSafeArea: false,
                            padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
                            gap: 4,
                            // Composer conditionally inserts this slot. Keep it
                            // non-null so the input row retains its element/focus.
                            topWidget: Visibility(
                              visible: !keyboardVisible,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                                child: Text(
                                  'Trò chuyện đang được chuẩn bị',
                                  textAlign: TextAlign.center,
                                  style: AppTypography.caption(context)
                                      .copyWith(fontSize: 11),
                                ),
                              ),
                            ),
                            backgroundColor: background,
                            inputFillColor: surface,
                            inputBorder: material.OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide(color: line),
                            ),
                            hintText: 'Nhắn với IterPrep…',
                            textColor: ink,
                            hintColor: muted,
                            keyboardAppearance: brightness,
                            maxLines: compactComposer ? 1 : 3,
                            attachmentIcon: null,
                            sendIcon: Semantics(
                              label: 'Gửi tin nhắn, chưa khả dụng',
                              child: const Icon(
                                CupertinoIcons.arrow_up_circle_fill,
                                size: 36,
                              ),
                            ),
                            // Until a real chat API exists, drafts stay here and
                            // are never presented as delivered or AI responses.
                            sendButtonDisabled: true,
                            inputClearMode: chat_ui.InputClearMode.never,
                            sendIconColor: primary,
                            emptyFieldSendIconColor: AppColors.resolve(
                              context,
                              AppColors.disabledInk,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
