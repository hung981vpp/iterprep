import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_ai_elements/flutter_ai_elements.dart';

import '../../../core/theme/app_theme.dart';

class AssistantWelcome extends StatelessWidget {
  const AssistantWelcome({super.key, required this.onSuggestion});
  final ValueChanged<String> onSuggestion;

  static const _prompts = {
    'Giải thích kiến thức': (
      CupertinoIcons.lightbulb,
      'Giải thích giúp tôi sự khác nhau giữa POST và PUT, kèm ví dụ.',
    ),
    'Gợi ý ôn tập': (
      CupertinoIcons.book,
      'Tôi nên ôn Python cho phỏng vấn Fresher như thế nào?',
    ),
    'Chọn mục tiêu': (
      CupertinoIcons.flag,
      'Hướng dẫn tôi chọn mục tiêu nghề nghiệp trong IterPrep.',
    ),
    'Giúp tôi làm bài': (
      CupertinoIcons.question_circle,
      'Tôi có thể tạm dừng và tiếp tục bài đánh giá như thế nào?',
    ),
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: AppSpacing.xxl),
      AiEmptyState(
        title: 'Mình có thể giúp gì?',
        subtitle:
            'Cùng gỡ một câu khó, tìm cách ôn tập\nhay khám phá IterPrep.',
        glyph: ExcludeSemantics(
          child: Icon(
            CupertinoIcons.sparkles,
            size: 36,
            color: AppColors.resolve(context, AppColors.primary),
          ),
        ),
        titleStyle: AppTypography.section(context).copyWith(fontSize: 26),
        subtitleStyle: AppTypography.body(context).copyWith(
          fontSize: 14,
          color: AppColors.resolve(context, AppColors.muted),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final columns = constraints.maxWidth / scale >= 300 ? 2 : 1;
            final entries = _prompts.entries.toList(growable: false);
            return Column(
              children: [
                for (var i = 0; i < entries.length; i += columns) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.sm),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (
                          var j = i;
                          j < i + columns && j < entries.length;
                          j++
                        ) ...[
                          if (j > i) const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: _SuggestionTile(
                              label: entries[j].key,
                              icon: entries[j].value.$1,
                              onPressed: () =>
                                  onSuggestion(entries[j].value.$2),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    ],
  );
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    onPressed: onPressed,
    child: Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.resolve(context, AppColors.surface),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.resolve(context, AppColors.line)),
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: AppColors.resolve(context, AppColors.paper),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Icon(
                icon,
                size: 18,
                color: AppColors.resolve(context, AppColors.primary),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              label,
              style: AppTypography.bodyStrong(context)
                  .copyWith(fontSize: 13.5, height: 1.4),
            ),
          ),
        ],
      ),
    ),
  );
}
