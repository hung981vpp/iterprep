import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import 'assistant_typography.dart';

class AssistantWelcome extends StatelessWidget {
  const AssistantWelcome({super.key, required this.onSuggestion});

  final ValueChanged<String> onSuggestion;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.resolve(context, AppColors.primary);
    final muted = AppColors.resolve(context, AppColors.muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: CupertinoButton(
              key: const ValueKey('assistant-learning-link'),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              onPressed: () => context.go('/learning'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.book, size: 16, color: muted),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'Lộ trình của tôi',
                      style: AssistantTypography.caption(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 52),
          ExcludeSemantics(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Icon(CupertinoIcons.sparkles, size: 34, color: accent),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Mình có thể giúp gì?',
            style: AssistantTypography.section(context)
                .copyWith(fontSize: 26, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Cùng gỡ một câu khó, tìm cách ôn tập\nhay khám phá IterPrep.',
            style: AssistantTypography.body(context)
                .copyWith(color: muted, fontSize: 14),
          ),
          const SizedBox(height: 28),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final (icon, title, prompt) in const [
                (
                  CupertinoIcons.lightbulb,
                  'Giải thích kiến thức',
                  'Giải thích giúp tôi sự khác nhau giữa POST và PUT, kèm ví dụ.',
                ),
                (
                  CupertinoIcons.compass,
                  'Gợi ý ôn tập',
                  'Tôi nên ôn Python cho phỏng vấn Fresher như thế nào?',
                ),
                (
                  CupertinoIcons.flag,
                  'Chọn mục tiêu',
                  'Hướng dẫn tôi chọn mục tiêu nghề nghiệp trong IterPrep.',
                ),
                (
                  CupertinoIcons.question_circle,
                  'Giúp tôi làm bài',
                  'Tôi có thể tạm dừng và tiếp tục bài đánh giá như thế nào?',
                ),
              ])
                _Suggestion(
                  icon: icon,
                  title: title,
                  onPressed: () => onSuggestion(prompt),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Suggestion extends StatelessWidget {
  const _Suggestion({
    required this.icon,
    required this.title,
    required this.onPressed,
  });
  final IconData icon;
  final String title;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    onPressed: onPressed,
    child: Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: AppColors.resolve(
          context,
          AppColors.surface,
        ).withValues(alpha: .6),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: AppColors.resolve(
            context,
            AppColors.line,
          ).withValues(alpha: .65),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 16,
            color: AppColors.resolve(context, AppColors.primary),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              title,
              style: AssistantTypography.caption(context).copyWith(
                fontSize: 12,
                color: AppColors.resolve(context, AppColors.ink),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
