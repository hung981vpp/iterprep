import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../domain/learning_plan.dart';

class LearningGoalSummary extends StatelessWidget {
  const LearningGoalSummary({super.key, required this.goal});
  final CareerGoal goal;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: Semantics(
        container: true,
        label: 'Mục tiêu ôn tập',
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
                    goal.role,
                    style: AppTypography.bodyStrong(context)
                        .copyWith(fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${goal.level} · ${goal.technology}',
                    style: AppTypography.caption(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Task completion is a learning count, never an ability estimate.
class LearningPlanOverview extends StatelessWidget {
  const LearningPlanOverview({
    super.key,
    required this.plan,
    required this.statusLabel,
    required this.statusTone,
  });
  final LearningPlan plan;
  final String statusLabel;
  final StatusTone statusTone;

  @override
  Widget build(BuildContext context) {
    final active = plan.status == 'ACTIVE';
    final draft = plan.status == 'DRAFT';
    final completed = plan.tasks
        .where((task) => task.status == 'COMPLETED')
        .length;
    return PaperCard(
      padding: AppSpacing.lg,
      borderColor: draft ? AppColors.choiceSelectedBorder : AppColors.line,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Phiên bản ${plan.version}',
                      style: AppTypography.caption(context),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      active
                          ? 'Tiếp tục ôn tập'
                          : draft
                          ? 'Bản nháp của bạn'
                          : 'Lộ trình đã lưu',
                      style: heading(22, context: context),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.resolve(context, AppColors.tint),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  draft ? CupertinoIcons.doc_text : CupertinoIcons.book,
                  size: 21,
                  color: AppColors.resolve(context, AppColors.kickerInk),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: StatusBadge(statusLabel, tone: statusTone),
          ),
          if (active && plan.usable && plan.tasks.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Đã hoàn thành $completed/${plan.tasks.length} nhiệm vụ',
              style: AppTypography.bodyStrong(context),
            ),
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              label: 'Tiến độ nhiệm vụ',
              value: '$completed trên ${plan.tasks.length}',
              child: ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    height: 6,
                    color: AppColors.resolve(context, AppColors.tint),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: completed / plan.tasks.length,
                      heightFactor: 1,
                      child: ColoredBox(
                        color: AppColors.resolve(context, AppColors.primary),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Chọn một bước bên dưới để tiếp tục học.',
              style: AppTypography.caption(context),
            ),
          ],
          if (!active) ...[
            const SizedBox(height: AppSpacing.md),
            Text(plan.summary, style: AppTypography.body(context)),
          ],
          const SizedBox(height: AppSpacing.sm),
          LearningDisclosure(
            title: Text(
              'Thông tin phiên bản',
              style: AppTypography.bodyStrong(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (active) ...[
                  Text(plan.summary, style: AppTypography.body(context)),
                  const SizedBox(height: AppSpacing.md),
                ],
                Text(
                  'Mã lộ trình: ${plan.id}',
                  style: AppTypography.tabular(AppTypography.caption(context)),
                ),
                Text(
                  'Dựa trên đánh giá: ${plan.assessmentId}',
                  style: AppTypography.tabular(AppTypography.caption(context)),
                ),
              ],
            ),
          ),
          if (!plan.usable) ...[
            const SizedBox(height: AppSpacing.md),
            const Notice(
              'Nội dung lịch sử chưa đủ điều kiện sử dụng hiện tại. Không dùng các nhiệm vụ dưới đây như chỉ dẫn đang có hiệu lực.',
              tone: NoticeTone.warning,
            ),
          ],
        ],
      ),
    );
  }
}

/// Local disclosure keeps Learning controls in the app palette and safe text flow.
class LearningDisclosure extends StatefulWidget {
  const LearningDisclosure({
    super.key,
    required this.title,
    required this.child,
  });
  final Widget title, child;

  @override
  State<LearningDisclosure> createState() => _LearningDisclosureState();
}

class _LearningDisclosureState extends State<LearningDisclosure> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CupertinoButton(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        onPressed: () => setState(() => _expanded = !_expanded),
        child: Semantics(
          expanded: _expanded,
          child: Row(
            children: [
              Expanded(child: widget.title),
              const SizedBox(width: AppSpacing.sm),
              AnimatedRotation(
                turns: _expanded ? .25 : 0,
                duration: Duration(
                  milliseconds: MediaQuery.disableAnimationsOf(context)
                      ? 0
                      : 180,
                ),
                child: Icon(
                  CupertinoIcons.chevron_right,
                  size: 16,
                  color: AppColors.resolve(context, AppColors.kickerInk),
                ),
              ),
            ],
          ),
        ),
      ),
      if (_expanded)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: widget.child,
        ),
    ],
  );
}
