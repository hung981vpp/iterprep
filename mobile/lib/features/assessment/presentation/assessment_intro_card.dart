import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../domain/assessment_readiness.dart';
import 'assessment_intro_illustration.dart';

/// Presentation only: readiness and the start action remain server-controlled.
class AssessmentIntroCard extends StatefulWidget {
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
  State<AssessmentIntroCard> createState() => _AssessmentIntroCardState();
}

class _AssessmentIntroCardState extends State<AssessmentIntroCard> {
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    final ready = widget.readiness?.ready == true;
    final exploratory = widget.readiness?.exploratory == true;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final showStatus =
        widget.loading || widget.failed || !ready || !exploratory;
    final status = widget.loading
        ? 'Đang kiểm tra'
        : widget.failed
        ? 'Chưa kết nối'
        : !ready
        ? 'Chưa mở'
        : 'Sẵn sàng';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Semantics(
              container: true,
              label: 'Mục tiêu đánh giá',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      CupertinoIcons.flag,
                      size: 16,
                      color: AppColors.resolve(context, AppColors.kickerInk),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.goal.role,
                          style: AppTypography.bodyStrong(context)
                              .copyWith(fontSize: 14),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.goal.level} · ${widget.goal.technology}',
                          style: AppTypography.caption(context),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        TweenAnimationBuilder<double>(
          key: ValueKey('assessment-welcome-${widget.goal.id}-$reducedMotion'),
          tween: Tween(begin: reducedMotion ? 1 : 0, end: 1),
          duration: Duration(milliseconds: reducedMotion ? 0 : 280),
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
              AssessmentIntroIllustration(
                height: MediaQuery.sizeOf(context).height < 500 ? 100 : 140,
              ),
              if (showStatus) ...[
                const SizedBox(height: AppSpacing.sm),
                Center(
                  child: StatusBadge(
                    status,
                    tone: widget.loading || widget.failed || !ready
                        ? StatusTone.neutral
                        : StatusTone.accent,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Semantics(
                header: true,
                child: Text(
                  'Hiểu mình hơn,\nhọc đúng hướng.',
                  textAlign: TextAlign.center,
                  style: heading(28, context: context),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Bắt đầu từ những gì bạn biết.\nKhông cần ôn tập trước.',
                textAlign: TextAlign.center,
                style: AppTypography.body(
                  context,
                ).copyWith(color: AppColors.resolve(context, AppColors.muted)),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        if (widget.loading) ...[
          const Center(child: CupertinoActivityIndicator()),
          const SizedBox(height: AppSpacing.md),
        ] else if (widget.failed) ...[
          const Notice(
            'Chưa kiểm tra được điều kiện đánh giá. Vui lòng tải lại.',
            tone: NoticeTone.error,
          ),
          const SizedBox(height: AppSpacing.md),
        ] else if (!ready) ...[
          Notice(
            widget.readiness?.reason ?? 'Chưa có thông tin điều kiện đánh giá.',
            tone: NoticeTone.warning,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        ActionButton(
          ready ? 'Bắt đầu đánh giá' : 'Đánh giá chưa mở',
          onPressed: widget.onStart,
        ),
        const SizedBox(height: AppSpacing.xl),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: _QuickGuide(CupertinoIcons.doc_text, 'Từng câu một'),
            ),
            const Expanded(
              child: _QuickGuide(
                CupertinoIcons.pause_circle,
                'Có thể tạm dừng',
              ),
            ),
            Expanded(
              child: _QuickGuide(
                CupertinoIcons.chart_bar,
                exploratory ? 'Phản hồi kỹ năng' : 'Xem kết quả',
              ),
            ),
          ],
        ),
        if (exploratory) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Bài thăm dò ghi nhận câu đúng theo kỹ năng, chưa kết luận mức năng lực.',
            textAlign: TextAlign.center,
            style: AppTypography.caption(context),
          ),
        ],
        if (ready) ...[
          const SizedBox(height: AppSpacing.lg),
          Container(
            height: 1,
            color: AppColors.resolve(context, AppColors.line),
          ),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            minimumSize: const Size(48, 48),
            onPressed: () => setState(() => _showDetails = !_showDetails),
            child: Semantics(
              expanded: _showDetails,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Về bài đánh giá',
                      style: AppTypography.bodyStrong(context),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _showDetails ? .5 : 0,
                    duration: Duration(milliseconds: reducedMotion ? 0 : 180),
                    child: Icon(
                      CupertinoIcons.chevron_down,
                      size: 16,
                      color: AppColors.resolve(context, AppColors.kickerInk),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_showDetails) ...[
            MutedText(widget.readiness!.reason),
            const SizedBox(height: AppSpacing.md),
            const MutedText(
              'Chọn phương án rồi nhấn gửi để xác nhận câu trả lời.',
            ),
            const SizedBox(height: AppSpacing.sm),
            const MutedText(
              'Bài làm được lưu khi tạm dừng; thời hạn của phiên vẫn giữ nguyên.',
            ),
          ],
        ],
      ],
    );
  }
}

class _QuickGuide extends StatelessWidget {
  const _QuickGuide(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
    child: Column(
      children: [
        _AssessmentIcon(icon),
        const SizedBox(height: AppSpacing.sm),
        Text(
          label,
          textAlign: TextAlign.center,
          style: AppTypography.caption(context).copyWith(
            color: AppColors.resolve(context, AppColors.ink),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    ),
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
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(
      icon,
      size: 20,
      color: AppColors.resolve(context, AppColors.kickerInk),
    ),
  );
}
