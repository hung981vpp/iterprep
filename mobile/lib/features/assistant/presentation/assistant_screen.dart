import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

class _AssistantChat extends StatefulWidget {
  const _AssistantChat({super.key});

  @override
  State<_AssistantChat> createState() => _AssistantChatState();
}

class _AssistantChatState extends State<_AssistantChat> {
  // Draft only: there is no chat transport, generated answer or persisted history.
  final _draft = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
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
  Widget build(BuildContext context) => CupertinoPageScaffold(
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
                      messages: const [],
                      emptyState: AssistantWelcome(onSuggestion: _suggest),
                    ),
                  ),
                  AssistantComposer(
                    key: const ValueKey('assistant-composer'),
                    controller: _draft,
                    focusNode: _focus,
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
