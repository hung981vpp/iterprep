import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';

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
  Widget build(BuildContext context) => PaperCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Kicker('Bước học tiếp theo'),
        const SizedBox(height: AppSpacing.md),
        Text(
          ready ? 'Lộ trình bắt đầu từ bạn' : 'Chuẩn bị lộ trình ôn tập',
          style: heading(24, context: context),
        ),
        const SizedBox(height: AppSpacing.sm),
        const MutedText(
          'Từ kết quả đánh giá phù hợp, AI đề xuất nội dung và tài liệu để bạn ôn tập từng bước.',
        ),
        const Hairline(space: AppSpacing.xl),
        const _LearningStep(
          number: '1',
          title: 'Đánh giá kiến thức',
          description: 'Cần kết quả đủ dữ liệu để lập lộ trình cá nhân hóa.',
        ),
        const SizedBox(height: AppSpacing.lg),
        const _LearningStep(
          number: '2',
          title: 'Xem đề xuất của AI',
          description: 'Kiểm tra chủ đề, nhiệm vụ và nguồn tham khảo.',
        ),
        const SizedBox(height: AppSpacing.lg),
        const _LearningStep(
          number: '3',
          title: 'Xác nhận rồi bắt đầu học',
          description: 'Lộ trình chỉ bắt đầu khi bạn đồng ý.',
        ),
        const SizedBox(height: AppSpacing.xl),
        if (!ready) ...[
          Notice(message, tone: NoticeTone.warning),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (onAssessment != null) ...[
          ActionButton('Tới màn Đánh giá', onPressed: onAssessment),
          const SizedBox(height: AppSpacing.md),
        ],
        ActionButton('Yêu cầu tạo lộ trình AI', onPressed: onGenerate),
        if (ready) ...[
          const SizedBox(height: AppSpacing.md),
          const MutedText(
            'Yêu cầu này tạo bản nháp để bạn xem trước, chưa tự bắt đầu lộ trình.',
          ),
        ],
      ],
    ),
  );
}

class _LearningStep extends StatelessWidget {
  const _LearningStep({
    required this.number,
    required this.title,
    required this.description,
  });
  final String number, title, description;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.resolve(context, AppColors.paper),
          shape: BoxShape.circle,
        ),
        child: Text(number, style: AppTypography.bodyStrong(context)),
      ),
      const SizedBox(width: AppSpacing.md),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTypography.bodyStrong(context)),
            const SizedBox(height: AppSpacing.xs),
            MutedText(description),
          ],
        ),
      ),
    ],
  );
}
