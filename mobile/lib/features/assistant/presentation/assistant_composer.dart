import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';

/// Local editor until a real chat transport exists. The package's AiComposer
/// clears on submission and cannot disable send independently of text entry.
class AssistantComposer extends StatelessWidget {
  const AssistantComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    this.compact = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool compact;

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
              Semantics(
                label: 'Gửi tin nhắn, chưa khả dụng',
                child: CupertinoButton(
                  padding: const EdgeInsets.all(6),
                  minimumSize: const Size(48, 48),
                  onPressed: null,
                  child: Icon(
                    CupertinoIcons.arrow_up_circle_fill,
                    size: 36,
                    color: AppColors.resolve(context, AppColors.disabledInk),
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
