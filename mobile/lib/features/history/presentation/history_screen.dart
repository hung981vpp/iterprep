import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../assessment/assessment_providers.dart';
import '../../assessment/presentation/assessment_screen.dart'
    show AssessmentResultsCard;
import '../../assessment/presentation/comparison_card.dart';
import '../../assessment/presentation/reassessment_controller.dart'
    show reassessmentMessage;
import '../../career/career.dart';
import 'history_controller.dart';
import '../../assessment/presentation/session_gateway.dart';

const _gap = SizedBox(height: AppSpacing.md);

/// `dd/MM/yyyy · HH:mm` in the device time zone.
String formatHistoryDate(DateTime value) {
  final d = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} · ${two(d.hour)}:${two(d.minute)}';
}

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(goalRefreshProvider),
        goal = ref.watch(goalProvider),
        v = ref.watch(assessmentHistoryProvider),
        c = ref.read(assessmentHistoryProvider.notifier),
        children = <Widget>[];
    final names = goal?.frameworkId == null
        ? const <String, String>{}
        : ref
                  .watch(assessmentSkillNamesProvider(goal!.frameworkId!))
                  .asData
                  ?.value ??
              const <String, String>{};
    if (sync.isLoading || v.loading) {
      children.add(const Center(child: CupertinoActivityIndicator()));
    } else if (sync.hasError || goal?.id == null) {
      children.add(
        const Notice(
          'Chọn và xác minh mục tiêu hiện tại để xem lịch sử.',
          tone: NoticeTone.warning,
        ),
      );
    } else {
      children.addAll([
        const Notice(
          'Đây là lịch sử đánh giá của mục tiêu hiện tại, không phải feedback luyện tập. Kết quả lịch sử không tự thay thế hồ sơ năng lực hiện tại. Thứ tự phân trang theo mã phiên, không phải ngày mới nhất.',
        ),
        _gap,
      ]);
      if (v.busy) {
        children.addAll([
          const Center(child: CupertinoActivityIndicator()),
          _gap,
        ]);
      }
      if (v.error != null) {
        children.addAll([Notice(v.error!, tone: NoticeTone.error), _gap]);
      }
      if (v.rows.isEmpty) {
        children.addAll([
          const Notice('Chưa có phiên đánh giá trong lịch sử.'),
          _gap,
        ]);
      }
      for (final row in v.rows) {
        final reassess = row.mode == 'REASSESS';
        children.addAll([
          PaperCard(
            padding: AppSpacing.lg,
            borderColor: v.selected?.session.id == row.id
                ? AppColors.choiceSelectedBorder
                : AppColors.line,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(
                      reassess ? 'REASSESS' : 'INITIAL',
                      tone: reassess ? StatusTone.accent : StatusTone.info,
                      icon: reassess
                          ? CupertinoIcons.arrow_2_circlepath
                          : CupertinoIcons.compass,
                    ),
                    StatusBadge(
                      switch (row.status) {
                        'ACTIVE' => 'Đang đánh giá',
                        'PAUSED' => 'Tạm dừng',
                        'COMPLETED' => 'Đã hoàn tất',
                        _ => 'Đã hủy',
                      },
                      tone: switch (row.status) {
                        'ACTIVE' => StatusTone.accent,
                        'PAUSED' => StatusTone.warning,
                        'COMPLETED' => StatusTone.success,
                        _ => StatusTone.neutral,
                      },
                    ),
                  ],
                ),
                _gap,
                Text(
                  reassess ? 'Đánh giá lại' : 'Đánh giá ban đầu',
                  style: AppTypography.cardTitle(context),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Bắt đầu: ${formatHistoryDate(row.createdAt)}',
                  style: AppTypography.tabular(AppTypography.caption(context)),
                ),
                if (row.finishedAt != null)
                  Text(
                    'Kết thúc: ${formatHistoryDate(row.finishedAt!)}',
                    style: AppTypography.tabular(
                      AppTypography.caption(context),
                    ),
                  ),
                if (row.baselineId != null)
                  Text(
                    'Bài gốc: ${row.baselineId}',
                    style: AppTypography.tabular(
                      AppTypography.caption(context),
                    ),
                  ),
                _gap,
                ActionButton(
                  'Xem kết quả lịch sử',
                  key: ValueKey('assessment-history-${row.id}'),
                  secondary: true,
                  onPressed: v.busy ? null : () => c.select(row.id),
                ),
              ],
            ),
          ),
          _gap,
        ]);
      }
      if (v.more) {
        children.addAll([
          ActionButton(
            'Tải thêm lịch sử đánh giá',
            secondary: true,
            onPressed: v.busy ? null : c.more,
          ),
          _gap,
        ]);
      }
      final selected = v.selected;
      if (selected != null) {
        children.addAll([
          const SectionTitle('Phiên lịch sử đang xem'),
          PaperCard(
            color: AppColors.paper,
            padding: AppSpacing.lg,
            child: Text(
              'Mã phiên: ${selected.session.id}',
              style: AppTypography.tabular(AppTypography.caption(context)),
            ),
          ),
          _gap,
        ]);
        if (selected.session.terminal) {
          children.add(
            AssessmentResultsCard(session: selected.session, names: names),
          );
        } else {
          children.addAll([
            const Notice(
              'Phiên này chưa kết thúc. Lịch sử chỉ đọc; quay về phiên hiện tại để tiếp tục.',
              tone: NoticeTone.warning,
            ),
            _gap,
            ActionButton(
              'Về phiên hiện tại',
              onPressed: () => context.push('/assessment'),
            ),
          ]);
        }
        if (selected.identity.mode == 'REASSESS') {
          children.addAll([
            _gap,
            ActionButton(
              'Phục hồi phiên đánh giá lại',
              secondary: true,
              onPressed: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => SessionGateway(session: selected.session),
                ),
              ),
            ),
          ]);
        }
        if (selected.comparison != null) {
          children.add(
            ComparisonCard(comparison: selected.comparison!, names: names),
          );
        }
        if (selected.comparisonCode != null) {
          children.addAll([
            _gap,
            Notice(
              reassessmentMessage(selected.comparisonCode),
              tone: NoticeTone.warning,
            ),
          ]);
        }
      }
    }
    children.addAll([
      const Hairline(space: AppSpacing.xl),
      ActionButton(
        'Tải lại lịch sử',
        secondary: true,
        onPressed: v.loading || v.busy
            ? null
            : () {
                ref.invalidate(goalRefreshProvider);
                c.refresh();
              },
      ),
      _gap,
      ActionButton(
        'Hồ sơ năng lực hiện tại',
        secondary: true,
        onPressed: () => context.push('/competency'),
      ),
    ]);
    return AppPage(
      title: 'Nhìn lại\nhành trình học.',
      eyebrow: 'Lịch sử đánh giá',
      back: true,
      children: children,
    );
  }
}
