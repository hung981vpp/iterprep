import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_ai_elements/flutter_ai_elements.dart';

import '../../../core/theme/app_theme.dart';

/// Data-only presentation. No chat controller, transport or provider calls.
class AssistantConversation extends StatelessWidget {
  const AssistantConversation({
    super.key,
    required this.messages,
    required this.emptyState,
    this.responding = false,
    this.failed = false,
    this.onRetry,
    this.onSourceTap,
    this.errorMessage,
  });

  final List<AiMessage> messages;
  final Widget emptyState;
  final bool responding, failed;
  final VoidCallback? onRetry;
  final String? errorMessage;
  final ValueChanged<SourcePart>? onSourceTap;

  @override
  Widget build(BuildContext context) {
    // Only public user/assistant content is supported in this learning surface.
    final visible = messages
        .where(
          (m) =>
              (m.role == AiRole.user || m.role == AiRole.assistant) &&
              m.parts.any((part) => part is TextPart || part is SourcePart),
        )
        .toList(growable: false);
    return Column(
      children: [
        Expanded(
          child: visible.isEmpty && !responding
              ? SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: emptyState,
                )
              : AiConversationView(
                  messages: visible,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(AppSpacing.xxl),
                  showLoader: responding,
                  messageBuilder: (_, message) => AssistantMessage(
                    key: ValueKey(message.id),
                    message: message,
                    onSourceTap: onSourceTap,
                  ),
                ),
        ),
        if (failed)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: AiErrorBanner(
              message:
                  errorMessage ??
                  'Chưa nhận được câu trả lời. Nội dung của bạn vẫn được giữ.',
              onRetry: onRetry,
            ),
          ),
      ],
    );
  }
}

class AssistantMessage extends StatelessWidget {
  const AssistantMessage({super.key, required this.message, this.onSourceTap});
  final AiMessage message;
  final ValueChanged<SourcePart>? onSourceTap;

  @override
  Widget build(BuildContext context) {
    final assistant = message.role == AiRole.assistant;
    final complete = message.status == AiMessageStatus.complete;
    final sources = message.parts
        .whereType<SourcePart>()
        .where(
          (s) =>
              (s.url.scheme == 'https' || s.url.scheme == 'http') &&
              s.url.host.isNotEmpty,
        )
        .toList(growable: false);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AiMessageBubble(
            message: message,
            // Sources are grouped below; internal reasoning, tool payloads,
            // files and unknown data are never rendered by default.
            partBuilder: (_, part, _) =>
                part is TextPart ? null : const SizedBox.shrink(),
          ),
          if (assistant && complete && sources.isNotEmpty) ...[
            Text(
              'Nguồn tham khảo',
              style: AppTypography.caption(context).copyWith(
                color: Color(
                  AppColors.resolve(context, AppColors.muted).toARGB32(),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            AiSources(sources: sources, maxVisible: 3, onTap: onSourceTap),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (assistant && complete && message.text.trim().isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox.square(
                dimension: 48,
                child: FittedBox(child: AiMessageActions(message: message)),
              ),
            ),
        ],
      ),
    );
  }
}
