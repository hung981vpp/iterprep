import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../assessment/domain/assessment_session.dart';
import '../../../assessment/domain/reassessment.dart';
import '../../../career/career.dart';
import '../../../learning/presentation/learning_controller.dart';

class HomeGoalSummary extends StatelessWidget {
  const HomeGoalSummary({super.key, required this.goal});
  final CareerGoal goal;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    onPressed: () => context.push('/goal'),
    child: Row(
      children: [
        const _TileIcon(CupertinoIcons.flag),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(goal.role, style: AppTypography.cardTitle(context)),
              const SizedBox(height: 4),
              Text(
                '${goal.level} · ${goal.technology}',
                style: AppTypography.caption(context),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Icon(
          CupertinoIcons.chevron_right,
          size: 15,
          color: AppColors.resolve(context, AppColors.muted),
        ),
      ],
    ),
  );
}

class HomeOverviewCards extends StatelessWidget {
  const HomeOverviewCards({
    super.key,
    required this.goalId,
    required this.assessment,
    required this.learning,
  });
  final String goalId;
  final AsyncValue<AssessmentSession?> assessment;
  final LearningView learning;

  @override
  Widget build(BuildContext context) {
    final session = assessment.asData?.value;
    final (value, detail) = assessment.isLoading
        ? ('Đang tải', 'Đang kiểm tra phiên')
        : assessment.hasError
        ? ('Chưa tải', 'Mở Đánh giá để thử lại')
        : session == null
        ? ('Chưa mở', 'Xem bài đánh giá phù hợp')
        : session.goalId != goalId
        ? ('Phiên khác', 'Xem lại mục tiêu của phiên')
        : (
            '${session.answeredCount}',
            'câu đã trả lời · ${_status(session.status)}',
          );
    final plan = learning.bundle?.active;
    var planValue = 'Đang tải', planDetail = 'Đang kiểm tra lộ trình';
    double? progress;
    if (learning.checkpoint.pending != null) {
      planValue = 'Xác minh';
      planDetail = 'Có thao tác đang chờ';
    } else if (learning.loading) {
      // Keep loading distinct from a confirmed empty plan.
    } else if (learning.error != null || learning.needsSync) {
      planValue = 'Chưa tải';
      planDetail = 'Mở lộ trình để thử lại';
    } else if (plan != null && plan.goalId != goalId) {
      planValue = 'Xem lại';
      planDetail = 'Lộ trình thuộc mục tiêu khác';
    } else if (plan != null && !plan.usable) {
      planValue = 'Cập nhật';
      planDetail = 'Lộ trình cần được kiểm tra';
    } else if (plan != null && plan.status == 'ACTIVE') {
      final done = plan.tasks
          .where((task) => task.status == 'COMPLETED')
          .length;
      planValue = plan.tasks.isEmpty ? 'Chưa có' : '$done/${plan.tasks.length}';
      planDetail = plan.tasks.isEmpty
          ? 'Lộ trình chưa có nhiệm vụ'
          : 'nhiệm vụ hoàn thành';
      if (plan.tasks.isNotEmpty) progress = done / plan.tasks.length;
    } else if (learning.bundle?.selected?.status == 'DRAFT' &&
        learning.bundle?.selected?.goalId == goalId) {
      planValue = 'Bản nháp';
      planDetail = 'Chờ bạn xác nhận';
    } else if (learning.bundle?.job?.running == true) {
      planValue = 'Đang tạo';
      planDetail = 'Lộ trình đang được chuẩn bị';
    } else if (learning.bundle != null) {
      planValue = 'Chưa có';
      planDetail = 'Chưa có lộ trình đang học';
    }
    return _Surface(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cards = [
            _MetricCard(
              icon: CupertinoIcons.doc_checkmark,
              title:
                  session?.goalId == goalId &&
                      session?.measurementMode == 'EXPLORATORY'
                  ? 'Phiên thăm dò'
                  : 'Phiên đánh giá',
              value: value,
              detail: detail,
              loading: assessment.isLoading,
              onPressed: () => context.go('/assessment'),
            ),
            _MetricCard(
              icon: CupertinoIcons.checkmark_seal,
              title: 'Nhiệm vụ học',
              value: planValue,
              detail: planDetail,
              loading: learning.loading,
              progress: progress,
              onPressed: () => context.go('/learning'),
            ),
          ];
          if (constraints.maxWidth < 260 ||
              MediaQuery.textScalerOf(context).scale(14) > 20) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cards[0],
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Container(
                    height: 1,
                    color: AppColors.resolve(context, AppColors.line),
                  ),
                ),
                cards[1],
              ],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[0]),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  color: AppColors.resolve(context, AppColors.line),
                ),
                Expanded(child: cards[1]),
              ],
            ),
          );
        },
      ),
    );
  }
}

class HomeQuickActions extends StatelessWidget {
  const HomeQuickActions({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final stacked =
          constraints.maxWidth < 300 ||
          MediaQuery.textScalerOf(context).scale(14) > 20;
      final actions = [
        _QuickAction(
          key: const ValueKey('home-nav-competency'),
          icon: CupertinoIcons.chart_bar_alt_fill,
          title: 'Hồ sơ năng lực',
          onPressed: () => context.push('/competency'),
        ),
        _QuickAction(
          key: const ValueKey('home-nav-learning'),
          icon: CupertinoIcons.book,
          title: 'Lộ trình học',
          onPressed: () => context.go('/learning'),
        ),
        _QuickAction(
          key: const ValueKey('home-nav-assistant'),
          icon: CupertinoIcons.sparkles,
          title: 'Trợ lý AI',
          onPressed: () => context.go('/ai'),
        ),
      ];
      if (stacked) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final action in actions)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: action),
          ],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: actions[i]),
            ],
          ],
        ),
      );
    },
  );
}

class HomeRecentActivity extends StatelessWidget {
  const HomeRecentActivity({super.key, required this.history, this.onRetry});
  final AsyncValue<List<AssessmentHistoryEntry>>? history;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final rows = [...?history?.asData?.value]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Hoạt động gần đây', style: AppTypography.section(context)),
            CupertinoButton(
              key: const ValueKey('home-history'),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              onPressed: () => context.push('/history'),
              child: Text('Xem lịch sử', style: AppTypography.caption(context)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _Surface(
          child: history == null
              ? Text(
                  'Mở lịch sử để xem các phiên đã lưu.',
                  style: AppTypography.caption(context),
                )
              : history!.isLoading
              ? const Center(child: CupertinoActivityIndicator())
              : history!.hasError
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Chưa tải được hoạt động.',
                      style: AppTypography.body(context),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: onRetry,
                      child: const Text('Thử lại'),
                    ),
                  ],
                )
              : rows.isEmpty
              ? Text(
                  'Chưa ghi nhận phiên đánh giá cho mục tiêu này.',
                  style: AppTypography.caption(context),
                )
              : Row(
                  children: [
                    const _TileIcon(CupertinoIcons.clock),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rows.first.mode == 'REASSESS'
                                ? 'Đánh giá lại'
                                : 'Đánh giá',
                            style: AppTypography.bodyStrong(context),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_status(rows.first.status)} · ${_date(rows.first.createdAt)}',
                            style: AppTypography.caption(context),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

String _status(String status) => switch (status) {
  'ACTIVE' => 'Đang làm',
  'PAUSED' => 'Tạm dừng',
  'COMPLETED' => 'Hoàn thành',
  'CANCELLED' => 'Đã dừng',
  _ => 'Xem trạng thái',
};
String _date(DateTime value) {
  final date = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} · ${two(date.hour)}:${two(date.minute)}';
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.detail,
    required this.onPressed,
    this.loading = false,
    this.progress,
  });
  final IconData icon;
  final String title, value, detail;
  final VoidCallback onPressed;
  final bool loading;
  final double? progress;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    onPressed: onPressed,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: AppColors.resolve(context, AppColors.kickerInk),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: AppTypography.caption(context)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: AppTypography.tabular(
              AppTypography.cardTitle(context).copyWith(
                fontSize: int.tryParse(value) != null || progress != null
                    ? 22
                    : 16,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(detail, style: AppTypography.caption(context)),
          if (progress != null) ...[
            const SizedBox(height: 12),
            Semantics(
              label: '$value nhiệm vụ hoàn thành',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  width: double.infinity,
                  height: 4,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ColoredBox(
                          color: AppColors.resolve(context, AppColors.tint),
                        ),
                      ),
                      FractionallySizedBox(
                        widthFactor: progress,
                        child: ColoredBox(
                          color: AppColors.resolve(
                            context,
                            AppColors.interactivePrimary,
                          ),
                          child: const SizedBox(height: 4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (loading)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: CupertinoActivityIndicator(radius: 7),
            ),
        ],
      ),
    ),
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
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
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.resolve(context, AppColors.tint),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              icon,
              size: 22,
              color: AppColors.resolve(context, AppColors.kickerInk),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTypography.caption(context)
                .copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
}

class _TileIcon extends StatelessWidget {
  const _TileIcon(this.icon);
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: AppColors.resolve(context, AppColors.paper),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(
      icon,
      size: 19,
      color: AppColors.resolve(context, AppColors.kickerInk),
    ),
  );
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.resolve(context, AppColors.surface),
      border: Border.all(color: AppColors.resolve(context, AppColors.line)),
      borderRadius: BorderRadius.circular(18),
    ),
    child: child,
  );
}
