import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';

/// Keep text/focus stable across IME changes and while awaiting a real reply.
class AssistantComposer extends StatelessWidget {
  const AssistantComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    this.compact = false,
    this.onSend,
    this.busy = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool compact;
  final VoidCallback? onSend;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.resolve(context, AppColors.surface),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: AppColors.resolve(context, AppColors.line)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: CupertinoTextField(
                  controller: controller,
                  focusNode: focusNode,
                  onTapOutside: (_) => focusNode.unfocus(),
                  placeholder: 'Nhắn với IterPrep…',
                  placeholderStyle: AppTypography.body(context).copyWith(
                    color: AppColors.resolve(context, AppColors.muted),
                  ),
                  style: AppTypography.body(context),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: null,
                  minLines: 1,
                  maxLines: compact ? 1 : 4,
                  keyboardAppearance: CupertinoTheme.brightnessOf(context),
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.newline,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (_, value, _) => Semantics(
                  label: busy ? 'Đang trả lời' : 'Gửi tin nhắn',
                  child: CupertinoButton(
                    padding: const EdgeInsets.all(6),
                    minimumSize: const Size(48, 48),
                    onPressed: busy || value.text.trim().isEmpty
                        ? null
                        : onSend,
                    child: busy
                        ? const CupertinoActivityIndicator()
                        : Icon(
                            CupertinoIcons.arrow_up_circle_fill,
                            size: 36,
                            color: AppColors.resolve(
                              context,
                              onSend == null
                                  ? AppColors.disabledInk
                                  : AppColors.ink,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
