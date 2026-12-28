import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_ai_elements/flutter_ai_elements.dart';

import '../../../core/theme/app_theme.dart';

/// Data-only presentation. No chat controller, transport or provider calls.
class AssistantConversation extends StatefulWidget {
  const AssistantConversation({
    super.key,
    required this.messages,
    required this.emptyState,
    this.responding = false,
    this.failed = false,
    this.stopped = false,
    this.onRetry,
    this.onSourceTap,
    this.errorMessage,
    this.scrollInterruptions,
    this.partialReply = '',
    this.partialReplyId = 'pending-reply',
  });

  final List<AiMessage> messages;
  final Widget emptyState;
  final bool responding, failed;
  final bool stopped;
  final VoidCallback? onRetry;
  final String? errorMessage;
  final ValueChanged<SourcePart>? onSourceTap;
  final Listenable? scrollInterruptions;
  final String partialReply, partialReplyId;

  @override
  State<AssistantConversation> createState() => _AssistantConversationState();
}

class _AssistantConversationState extends State<AssistantConversation> {
  final _scroll = ScrollController();
  int _scrollGeneration = 0;

  // Reparenting during hot reload can briefly attach both transcript views.
  ScrollPosition? get _position =>
      _scroll.positions.length == 1 ? _scroll.position : null;

  @override
  void initState() {
    super.initState();
    widget.scrollInterruptions?.addListener(_stopAutomaticScroll);
  }

  @override
  void didUpdateWidget(AssistantConversation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollInterruptions != widget.scrollInterruptions) {
      oldWidget.scrollInterruptions?.removeListener(_stopAutomaticScroll);
      widget.scrollInterruptions?.addListener(_stopAutomaticScroll);
    }
    if (oldWidget.messages.lastOrNull?.id != widget.messages.lastOrNull?.id ||
        oldWidget.messages.lastOrNull?.text !=
            widget.messages.lastOrNull?.text ||
        oldWidget.partialReply != widget.partialReply) {
      _scheduleLatest();
    }
  }

  void _stopAutomaticScroll() {
    _scrollGeneration++;
    final position = _position;
    if (position != null && position.isScrollingNotifier.value) {
      _scroll.jumpTo(position.pixels);
    }
  }

  void _scheduleLatest() {
    final generation = ++_scrollGeneration;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _revealLatest(generation),
    );
  }

  bool _refreshScrollMetrics(ScrollMetricsNotification notification) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    return false;
  }

  Future<void> _revealLatest(int generation) async {
    final position = _position;
    if (!mounted ||
        generation != _scrollGeneration ||
        position == null ||
        !position.hasContentDimensions) {
      return;
    }
    final target = position.maxScrollExtent;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      await _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
    if (!mounted || generation != _scrollGeneration) return;
    // Lazy message layout can revise the estimated extent during the scroll.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          generation == _scrollGeneration &&
          (_position?.extentAfter ?? 0) > 1) {
        _revealLatest(generation);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _scrollGeneration++;
    widget.scrollInterruptions?.removeListener(_stopAutomaticScroll);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Only public user/assistant content is supported in this learning surface.
    final visible =
        [
              ...widget.messages,
              if (widget.partialReply.isNotEmpty)
                AiMessage(
                  id: widget.partialReplyId,
                  role: AiRole.assistant,
                  status: widget.responding
                      ? AiMessageStatus.streaming
                      : AiMessageStatus.error,
                  parts: [TextPart(widget.partialReply)],
                ),
            ]
            .where(
              (m) =>
                  (m.role == AiRole.user || m.role == AiRole.assistant) &&
                  m.parts.any((part) => part is TextPart || part is SourcePart),
            )
            .toList(growable: false);
    return Column(
      children: [
        if (widget.failed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: AiErrorBanner(
              message:
                  widget.errorMessage ??
                  'Chưa nhận được câu trả lời. Nội dung của bạn vẫn được giữ.',
              onRetry: widget.onRetry,
            ),
          ),
        Expanded(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: _refreshScrollMetrics,
            child: Stack(
              fit: StackFit.expand,
              children: [
                visible.isEmpty && !widget.responding
                    ? SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        child: widget.emptyState,
                      )
                    : NotificationListener<ScrollStartNotification>(
                        onNotification: (notification) {
                          if (notification.dragDetails != null) {
                            _scrollGeneration++;
                          }
                          return false;
                        },
                        child: AiConversationView(
                          messages: visible,
                          scrollController: _scroll,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: AppSpacing.xxl,
                          ),
                          showLoader:
                              widget.responding && widget.partialReply.isEmpty,
                          loadingBuilder: (_) => Semantics(
                            label: 'Đang soạn câu trả lời',
                            child: const ExcludeSemantics(
                              child: AssistantMessage.waiting(),
                            ),
                          ),
                          messageBuilder: (_, message) => AssistantMessage(
                            key: ValueKey(message.id),
                            message: message,
                            onSourceTap: widget.onSourceTap,
                          ),
                        ),
                      ),
                Positioned(
                  bottom: 8,
                  left: 0,
                  right: 0,
                  child: AnimatedBuilder(
                    animation: _scroll,
                    builder: (context, _) {
                      final position = _position;
                      if (visible.isEmpty ||
                          position == null ||
                          !position.hasContentDimensions ||
                          position.extentAfter <= 48) {
                        return const SizedBox.shrink();
                      }
                      return Center(
                        child: Semantics(
                          label: AiLocalizations.of(context).scrollToLatest,
                          button: true,
                          child: CupertinoButton(
                            key: const ValueKey('assistant-scroll-latest'),
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(48, 48),
                            onPressed: _scheduleLatest,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.brandCream,
                                border: Border.all(
                                  color: AppColors.resolve(
                                    context,
                                    AppColors.homeHeaderSurface,
                                  ),
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x28000000),
                                    blurRadius: 10,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(
                                CupertinoIcons.arrow_down_circle_fill,
                                size: 36,
                                color: AppColors.resolve(
                                  context,
                                  AppColors.homeHeaderSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.stopped)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xxl,
              vertical: AppSpacing.sm,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Đã dừng trả lời',
                style: AppTypography.caption(
                  context,
                ).copyWith(color: AppColors.resolve(context, AppColors.muted)),
              ),
            ),
          ),
      ],
    );
  }
}

class AssistantMessage extends StatelessWidget {
  const AssistantMessage({super.key, required this.message, this.onSourceTap})
    : _waiting = false;

  // Presentation only: this placeholder is never added to chat history.
  const AssistantMessage.waiting({super.key})
    : message = const AiMessage(
        id: 'waiting-indicator',
        role: AiRole.assistant,
        status: AiMessageStatus.streaming,
        parts: [TextPart('')],
      ),
      onSourceTap = null,
      _waiting = true;

  final AiMessage message;
  final ValueChanged<SourcePart>? onSourceTap;
  final bool _waiting;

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
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AiMessageBubble(
          message: message,
          // Sources are grouped below; internal reasoning, tool payloads,
          // files and unknown data are never rendered by default.
          partBuilder: (_, part, _) {
            if (part is! TextPart) return const SizedBox.shrink();
            if (!assistant) return null;
            final firstText = message.parts.whereType<TextPart>().first;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (identical(part, firstText)) ...[
                  Text(
                    'Trợ lý AI IterPrep',
                    style: AppTypography.caption(context).copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.resolve(context, AppColors.muted),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                if (_waiting)
                  const SizedBox(
                    height: 20,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AiLoader(dotSize: 5, dotSpacing: 4),
                    ),
                  )
                else
                  AiResponse(text: part.text),
              ],
            );
          },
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
              child: FittedBox(
                alignment: Alignment.topLeft,
                child: AiMessageActions(message: message, iconSize: 11),
              ),
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
      child: assistant
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 28,
                    height: 28,
                    margin: const EdgeInsets.only(top: 4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.resolve(context, AppColors.tint),
                    ),
                    child: Icon(
                      CupertinoIcons.sparkles,
                      size: 16,
                      color: AppColors.resolve(context, AppColors.primary),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Padding(
                    // Balance the avatar (28) and its gap (6) on the other side.
                    padding: const EdgeInsetsDirectional.only(end: 34),
                    child: content,
                  ),
                ),
              ],
            )
          : content,
    );
  }
}
