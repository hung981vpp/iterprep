import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import 'learning_journey_illustration.dart';

/// Explains the next step without generating or activating a plan on entry.
class LearningIntroCard extends StatelessWidget {
  const LearningIntroCard({
    super.key,
    required this.ready,
    required this.message,
    required this.onGenerate,
    this.onAssessment,
  });
  final bool ready;
  final String message;
  final VoidCallback? onGenerate, onAssessment;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
          duration: Duration(milliseconds: reduceMotion ? 0 : 280),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) => Opacity(
            opacity: value,
            child: Transform.translate(
              offset: Offset(0, 10 * (1 - value)),
              child: child,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LearningJourneyIllustration(),
              const SizedBox(height: AppSpacing.md),
              Semantics(
                header: true,
                child: Text(
                  ready
                      ? 'Lộ trình bắt đầu từ bạn'
                      : 'Chuẩn bị lộ trình ôn tập',
                  textAlign: TextAlign.center,
                  style: heading(28, context: context),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Ôn đúng chủ đề, học từng bước.\nAI gợi ý từ kết quả đánh giá phù hợp.',
                textAlign: TextAlign.center,
                style: AppTypography.body(
                  context,
                ).copyWith(color: AppColors.resolve(context, AppColors.muted)),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (!ready) ...[
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.resolve(context, AppColors.paper),
              borderRadius: BorderRadius.circular(AppRadius.input),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  CupertinoIcons.info_circle,
                  size: 17,
                  color: AppColors.resolve(context, AppColors.kickerInk),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(message, style: AppTypography.caption(context)),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (onAssessment != null) ...[
          ActionButton('Tới màn Đánh giá', onPressed: onAssessment),
          const SizedBox(height: AppSpacing.sm),
        ],
        ActionButton(
          'Yêu cầu tạo lộ trình AI',
          onPressed: onGenerate,
          secondary: onAssessment != null,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Bạn xem bản nháp và xác nhận trước khi bắt đầu học.',
          textAlign: TextAlign.center,
          style: AppTypography.caption(context),
        ),
        const SizedBox(height: AppSpacing.xl),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _LearningHint(
                CupertinoIcons.doc_checkmark,
                'Đánh giá\nkiến thức',
              ),
            ),
            Expanded(
              child: _LearningHint(
                CupertinoIcons.sparkles,
                'Xem đề xuất\ncủa AI',
              ),
            ),
            Expanded(
              child: _LearningHint(CupertinoIcons.book, 'Xác nhận\nrồi học'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }
}

class _LearningHint extends StatelessWidget {
  const _LearningHint(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
    child: Column(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.resolve(context, AppColors.paper),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(
            icon,
            size: 19,
            color: AppColors.resolve(context, AppColors.kickerInk),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          label,
          textAlign: TextAlign.center,
          style: AppTypography.caption(context)
              .copyWith(color: AppColors.resolve(context, AppColors.ink)),
        ),
      ],
    ),
  );
}
