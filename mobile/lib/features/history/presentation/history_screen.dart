import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
        const Notice('Chọn và xác minh mục tiêu hiện tại để xem lịch sử.'),
      );
    } else {
      children.add(
        const Notice(
          'Đây là lịch sử đánh giá của mục tiêu hiện tại, không phải feedback luyện tập. Kết quả lịch sử không tự thay thế hồ sơ năng lực hiện tại. Thứ tự phân trang theo mã phiên, không phải ngày mới nhất.',
        ),
      );
      if (v.busy) {
        children.add(const Center(child: CupertinoActivityIndicator()));
      }
      if (v.error != null) children.add(Notice(v.error!));
      if (v.rows.isEmpty) {
        children.add(const Notice('Chưa có phiên đánh giá trong lịch sử.'));
      }
      for (final row in v.rows) {
        children.addAll([
          const SizedBox(height: 12),
          PaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  row.mode == 'REASSESS' ? 'Đánh giá lại' : 'Đánh giá ban đầu',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(switch (row.status) {
                  'ACTIVE' => 'Đang đánh giá',
                  'PAUSED' => 'Tạm dừng',
                  'COMPLETED' => 'Đã hoàn tất',
                  _ => 'Đã hủy',
                }),
                MutedText('Bắt đầu: ${row.createdAt.toLocal()}'),
                if (row.baselineId != null)
                  MutedText('Bài gốc: ${row.baselineId}'),
                ActionButton(
                  'Xem kết quả lịch sử',
                  key: ValueKey('assessment-history-${row.id}'),
                  secondary: true,
                  onPressed: v.busy ? null : () => c.select(row.id),
                ),
              ],
            ),
          ),
        ]);
      }
      if (v.more) {
        children.add(
          ActionButton(
            'Tải thêm lịch sử đánh giá',
            secondary: true,
            onPressed: v.busy ? null : c.more,
          ),
        );
      }
      final selected = v.selected;
      if (selected != null) {
        children.addAll([
          const SectionTitle('Phiên lịch sử đang xem'),
          MutedText('Mã phiên: ${selected.session.id}'),
        ]);
        if (selected.session.terminal) {
          children.add(
            AssessmentResultsCard(session: selected.session, names: names),
          );
        } else {
          children.addAll([
            const Notice(
              'Phiên này chưa kết thúc. Lịch sử chỉ đọc; quay về phiên hiện tại để tiếp tục.',
            ),
            ActionButton(
              'Về phiên hiện tại',
              onPressed: () => context.push('/assessment'),
            ),
          ]);
        }
        if (selected.identity.mode == 'REASSESS') {
          children.add(
            ActionButton(
              'Phục hồi phiên đánh giá lại',
              secondary: true,
              onPressed: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => SessionGateway(session: selected.session),
                ),
              ),
            ),
          );
        }
        if (selected.comparison != null) {
          children.add(
            ComparisonCard(comparison: selected.comparison!, names: names),
          );
        }
        if (selected.comparisonCode != null) {
          children.add(Notice(reassessmentMessage(selected.comparisonCode)));
        }
      }
    }
    children.addAll([
      const SizedBox(height: 16),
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
      const SizedBox(height: 12),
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
