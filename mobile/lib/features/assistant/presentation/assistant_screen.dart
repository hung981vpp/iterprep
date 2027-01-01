import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_ai_elements/flutter_ai_elements.dart';

import '../../../shared/widgets/widgets.dart';

import '../assistant_providers.dart';

import '../../auth/auth_providers.dart';
import 'assistant_composer.dart';
import 'assistant_conversation.dart';
import 'assistant_elements_theme.dart';
import 'assistant_welcome.dart';

class AssistantScreen extends ConsumerWidget {
  const AssistantScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId =
        ref.watch(authSessionProvider).asData?.value.account?.id ??
        ref.watch(authRepositoryProvider).current.account?.id;
    return _AssistantChat(key: ValueKey(userId));
  }
}

class _AssistantChat extends ConsumerStatefulWidget {
  const _AssistantChat({super.key});

  @override
  ConsumerState<_AssistantChat> createState() => _AssistantChatState();
}

class _AssistantChatState extends ConsumerState<_AssistantChat> {
  final _draft = TextEditingController();
  final _focus = FocusNode();
  final _composerTaps = ValueNotifier<int>(0);

  @override
  void dispose() {
    _draft.dispose();
    _focus.dispose();
    _composerTaps.dispose();
    super.dispose();
  }

  void _suggest(String text) {
    _draft.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
  }

  void _stopReply() {
    ref.read(assistantControllerProvider.notifier).stop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(assistantControllerProvider);
    final signedIn =
        ref.watch(authSessionProvider).asData?.value.account != null ||
        ref.watch(authRepositoryProvider).current.account != null;
    Future<void> send() async {
      final text = _draft.text;
      final sending = ref.read(assistantControllerProvider.notifier).send(text);
      final submitted = ref.read(assistantControllerProvider);
      if (submitted.busy && submitted.pending?.text == text.trim()) {
        _draft.clear();
      }
      await sending;
    }

    return CupertinoPageScaffold(
      navigationBar: AppNavigationBar(
        title: 'Trợ lý AI',
        textScaler: MediaQuery.textScalerOf(context),
      ),
      child: SafeArea(
        child: Semantics(
          container: true,
          label: 'Trợ lý IterPrep',
          child: AssistantElementsTheme(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  children: [
                    Expanded(
                      child: AssistantConversation(
                        scrollInterruptions: _composerTaps,
                        messages: [
                          for (final m in [
                            ...state.messages,
                            if (state.pending != null) state.pending!,
                          ])
                            AiMessage(
                              id: m.id,
                              role: m.role == 'user'
                                  ? AiRole.user
                                  : AiRole.assistant,
                              parts: [TextPart(m.text)],
                            ),
                        ],
                        partialReply: state.partialReply,
                        partialReplyId: '${state.pending?.id}-reply',
                        responding: state.busy,
                        stopped: state.stopped == true,
                        failed: state.error != null,
                        errorMessage: state.error,
                        onRetry: state.canRetry
                            ? () => ref
                                  .read(assistantControllerProvider.notifier)
                                  .retry()
                            : null,
                        emptyState: AssistantWelcome(onSuggestion: _suggest),
                      ),
                    ),
                    AssistantComposer(
                      key: const ValueKey('assistant-composer'),
                      controller: _draft,
                      focusNode: _focus,
                      onTap: () => _composerTaps.value++,
                      busy: state.busy,
                      onSend: signedIn ? send : null,
                      onStop: _stopReply,
                      compact:
                          MediaQuery.viewInsetsOf(context).bottom > 0 &&
                          MediaQuery.sizeOf(context).height -
                                  MediaQuery.viewInsetsOf(context).bottom <
                              300,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
