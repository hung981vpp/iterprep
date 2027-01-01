import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../domain/assessment_readiness.dart';

/// Presentation only: readiness and the start action remain server-controlled.
class AssessmentIntroCard extends StatelessWidget {
  const AssessmentIntroCard({
    super.key,
    required this.goal,
    required this.readiness,
    required this.loading,
    required this.failed,
    required this.onStart,
  });

  final CareerGoal goal;
  final AssessmentReadiness? readiness;
  final bool loading, failed;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final ready = readiness?.ready == true;
    final exploratory = readiness?.exploratory == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _AssessmentIcon(CupertinoIcons.flag),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Kicker('Mục tiêu đánh giá'),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          goal.role,
                          style: AppTypography.cardTitle(context),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        MutedText('${goal.level} · ${goal.technology}'),
                      ],
                    ),
                  ),
                ],
              ),
              const Hairline(space: AppSpacing.xl),
              StatusBadge(
                loading
                    ? 'Đang kiểm tra'
                    : failed
                    ? 'Chưa kết nối'
                    : !ready
                    ? 'Chưa mở'
                    : exploratory
                    ? 'Đánh giá thăm dò'
                    : 'Sẵn sàng',
                tone: loading || failed || !ready
                    ? StatusTone.neutral
                    : StatusTone.accent,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Hiểu kiến thức của bạn',
                style: heading(24, context: context),
              ),
              const SizedBox(height: AppSpacing.sm),
              const MutedText(
                'Trả lời theo hiểu biết hiện tại. Bạn không cần ôn trước khi bắt đầu.',
              ),
              const SizedBox(height: AppSpacing.xl),
              const AssessmentGuideRow(
                icon: CupertinoIcons.doc_text,
                title: 'Mỗi lần một câu',
                description: 'Chọn phương án rồi nhấn gửi để xác nhận.',
              ),
              const SizedBox(height: AppSpacing.lg),
              const AssessmentGuideRow(
                icon: CupertinoIcons.pause_circle,
                title: 'Có thể tạm dừng',
                description:
                    'Bài làm được lưu; thời hạn của phiên vẫn giữ nguyên.',
              ),
              const SizedBox(height: AppSpacing.lg),
              AssessmentGuideRow(
                icon: CupertinoIcons.chart_bar,
                title: exploratory
                    ? 'Phản hồi theo kỹ năng'
                    : 'Xem kết quả sau bài làm',
                description: exploratory
                    ? 'Ghi nhận câu đúng, chưa kết luận mức năng lực.'
                    : 'Chỉ hiển thị kết luận khi có đủ dữ liệu phù hợp.',
              ),
              const SizedBox(height: AppSpacing.xl),
              if (loading)
                const Center(child: CupertinoActivityIndicator())
              else if (failed)
                const Notice(
                  'Chưa kiểm tra được điều kiện đánh giá. Vui lòng tải lại.',
                  tone: NoticeTone.error,
                )
              else if (!ready)
                Notice(
                  readiness?.reason ?? 'Chưa có thông tin điều kiện đánh giá.',
                  tone: NoticeTone.warning,
                ),
              if (loading || failed || !ready)
                const SizedBox(height: AppSpacing.lg),
              ActionButton(
                ready ? 'Bắt đầu đánh giá' : 'Đánh giá chưa mở',
                onPressed: onStart,
              ),
              if (ready) ...[
                const SizedBox(height: AppSpacing.md),
                CupertinoExpansionTile(
                  title: Text(
                    'Về bài đánh giá',
                    style: AppTypography.bodyStrong(context),
                  ),
                  child: MutedText(readiness!.reason),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class AssessmentGuideRow extends StatelessWidget {
  const AssessmentGuideRow({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
  });
  final IconData icon;
  final String title, description;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _AssessmentIcon(icon),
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

class _AssessmentIcon extends StatelessWidget {
  const _AssessmentIcon(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: AppColors.resolve(context, AppColors.paper),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(
      icon,
      size: 20,
      color: AppColors.resolve(context, AppColors.kickerInk),
    ),
  );
}
