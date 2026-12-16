import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/widgets.dart';
import '../../auth/auth_providers.dart';
import '../../career/career.dart';
import '../../learning/presentation/learning_controller.dart';
import '../../learning/presentation/learning_screen.dart' show taskStatus;
import '../domain/reassessment.dart';
import '../reassessment_providers.dart';
import 'assessment_screen.dart'
    show AssessmentQuestionCard, AssessmentResultsCard;
import 'comparison_card.dart';
import 'reassessment_controller.dart';

class ReassessmentScreen extends ConsumerWidget {
  const ReassessmentScreen({
    super.key,
    required this.planId,
    required this.taskId,
    this.sourceGoal,
    this.baselineId,
  });
  final String planId, taskId;
  final String? sourceGoal, baselineId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(authSessionProvider);
    final goal = ref.watch(goalProvider),
        sync = ref.watch(goalRefreshProvider),
        children = <Widget>[];
    if (sync.isLoading) {
      children.add(const Center(child: CupertinoActivityIndicator()));
    } else if (sync.hasError ||
        goal?.id == null ||
        sourceGoal != goal!.id ||
        baselineId == null) {
      children.add(
        const Notice(
          'Chưa xác minh được mục tiêu và bài đánh giá gốc của nhiệm vụ. Hãy mở lại từ lộ trình hiện tại.',
        ),
      );
    } else {
      final scope = ReassessmentScope(goal.id!, planId, taskId, baselineId!),
          provider = reassessmentControllerProvider(scope);
      final view = ref.watch(provider),
          controller = ref.read(provider.notifier),
          b = view.bundle;
      final disabled =
          view.loading ||
          view.busy ||
          view.needsSync ||
          view.checkpoint.pending != null;
      if (view.loading || view.busy) {
        children.add(const Center(child: CupertinoActivityIndicator()));
      }
      if (view.error != null) children.add(Notice(view.error!));
      if (view.checkpoint.pending != null) {
        children.addAll([
          const Notice(
            'Có yêu cầu chưa xác nhận được kết quả. Thử lại giữ nguyên yêu cầu; không mở một bài khác để thay thế.',
          ),
          ActionButton(
            view.checkpoint.attempts >= 3
                ? 'Đã đạt giới hạn 3 lần gửi'
                : 'Thử lại yêu cầu đánh giá',
            onPressed:
                view.loading ||
                    view.busy ||
                    view.needsSync ||
                    view.checkpoint.attempts >= 3
                ? null
                : controller.retry,
          ),
        ]);
      }
      if (b != null) {
        children.addAll([
          PaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  b.task.title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Text(b.task.content),
                const SizedBox(height: 8),
                Text('Tiêu chí: ${b.task.criteria}'),
                MutedText(taskStatus(b.task.status)),
                const MutedText('Đã ghim bài đánh giá gốc của lộ trình.'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Notice(
            'Đây là đánh giá lại độc lập. Câu đã xem khi đánh giá hoặc luyện tập được loại theo quy định; lượt luyện tập không được đưa vào ước lượng năng lực.',
          ),
          if (!b.plan.usable || b.plan.status != 'ACTIVE')
            const Notice(
              'Lộ trình không còn đang sử dụng được. Bạn vẫn có thể xem kết quả lịch sử; quay lại lộ trình để kiểm tra bước phục hồi.',
            ),
          if (!b.prerequisitesMet)
            const Notice(
              'Hãy hoàn thành các nhiệm vụ học bắt buộc và kiểm tra đúng lộ trình đang hoạt động trước khi đánh giá lại.',
            ),
          if (b.foreignSession) ...[
            const Notice(
              'Bạn có một phiên khác đang mở. Không thay phiên đó bằng đánh giá lại của nhiệm vụ này.',
            ),
            ActionButton(
              'Xem phiên đang mở',
              secondary: true,
              onPressed: () => context.push('/assessment'),
            ),
          ],
        ]);
        final record = b.record, s = record?.session;
        if (record != null) {
          children.addAll([
            const SizedBox(height: 16),
            const MutedText('Phiên đánh giá lại đã xác minh đúng bài gốc'),
            const SizedBox(height: 12),
          ]);
          if (s!.terminal) {
            children.add(AssessmentResultsCard(session: s, names: b.names));
            if (record.comparison != null) {
              children.add(
                ComparisonCard(comparison: record.comparison!, names: b.names),
              );
            }
            if (record.comparisonCode != null) {
              children.add(Notice(reassessmentMessage(record.comparisonCode)));
            }
            if (s.status == 'COMPLETED') {
              children.addAll([
                const SizedBox(height: 16),
                ActionButton(
                  'Xác nhận nhiệm vụ đánh giá lại',
                  onPressed:
                      disabled ||
                          !controller.allowed(b, ReassessmentAction.complete)
                      ? null
                      : () => _confirm(
                          context,
                          ref,
                          scope,
                          ReassessmentAction.complete,
                        ),
                ),
                const MutedText(
                  'Kết quả có thể hợp lệ để đo năng lực nhưng chưa đủ điều kiện cho nhiệm vụ học này. Thời điểm và bằng chứng do máy chủ kiểm tra.',
                ),
                const SizedBox(height: 12),
                ActionButton(
                  'Xem hồ sơ năng lực hiện tại',
                  secondary: true,
                  onPressed: () => context.push('/competency'),
                ),
              ]);
            }
          } else {
            children.add(
              MutedText(
                'Đã trả lời ${s.answeredCount} câu · ${s.status == 'PAUSED' ? 'Tạm dừng' : 'Đang đánh giá lại'}',
              ),
            );
            if (s.status == 'ACTIVE' && s.question != null) {
              children.add(
                AssessmentQuestionCard(
                  key: ValueKey('${scope.key}:${s.id}:${s.question!.itemId}'),
                  question: s.question!,
                  disabled: disabled || !b.taskUsable || b.foreignSession,
                  submit: (id) =>
                      controller.act(ReassessmentAction.answer, option: id),
                ),
              );
            }
            for (final entry in [
              (ReassessmentAction.pause, 'Tạm dừng đánh giá lại'),
              (ReassessmentAction.resume, 'Tiếp tục đánh giá lại'),
              (ReassessmentAction.next, 'Nhận câu đánh giá tiếp theo'),
              (ReassessmentAction.finish, 'Kết thúc khi đủ điều kiện'),
              (ReassessmentAction.cancel, 'Hủy phiên đánh giá lại'),
            ]) {
              if (controller.allowed(b, entry.$1)) {
                children.addAll([
                  const SizedBox(height: 10),
                  ActionButton(
                    entry.$2,
                    secondary: true,
                    onPressed: disabled
                        ? null
                        : () {
                            if ({
                              ReassessmentAction.cancel,
                              ReassessmentAction.finish,
                            }.contains(entry.$1)) {
                              _confirm(context, ref, scope, entry.$1);
                            } else {
                              controller.act(entry.$1);
                            }
                          },
                  ),
                ]);
              }
            }
          }
        }
        if (s == null || s.terminal) {
          children.addAll([
            const SizedBox(height: 16),
            Notice(reassessmentMessage(b.readinessCode)),
            ActionButton(
              s?.status == 'COMPLETED'
                  ? 'Bắt đầu lần đánh giá lại mới'
                  : 'Bắt đầu đánh giá lại',
              onPressed:
                  disabled || !controller.allowed(b, ReassessmentAction.start)
                  ? null
                  : () => controller.act(ReassessmentAction.start),
            ),
          ]);
        }
        if (b.task.status == 'COMPLETED' && b.task.reassessmentId != null) {
          children.addAll([
            const SizedBox(height: 16),
            const Notice(
              'Máy chủ đã xác nhận nhiệm vụ đánh giá lại. Bạn có thể yêu cầu bản nháp điều chỉnh ở lộ trình; bản mới chỉ kích hoạt sau khi bạn xác nhận.',
            ),
            ActionButton(
              'Về lộ trình để điều chỉnh',
              onPressed: () {
                ref.invalidate(learningControllerProvider);
                context.go('/learning');
              },
            ),
          ]);
        }
        final previous = b.history.where(
          (r) => r.mode == 'REASSESS' && r.baselineId == scope.baselineId,
        );
        if (previous.isNotEmpty) {
          children.add(const SectionTitle('Các lần đánh giá lại cùng bài gốc'));
        }
        for (final row in previous) {
          children.add(
            ActionButton(
              'Xem đánh giá lại ngày ${row.createdAt.day}/${row.createdAt.month}/${row.createdAt.year}',
              key: ValueKey('reassessment-history-${row.id}'),
              secondary: true,
              onPressed: disabled ? null : () => controller.select(row.id),
            ),
          );
        }
      }
      children.addAll([
        const SizedBox(height: 16),
        ActionButton(
          'Tải lại đánh giá lại',
          secondary: true,
          onPressed: view.loading || view.busy
              ? null
              : () {
                  ref.invalidate(goalRefreshProvider);
                  controller.refresh();
                },
        ),
      ]);
    }
    children.addAll([
      const SizedBox(height: 16),
      ActionButton(
        'Lịch sử đánh giá',
        secondary: true,
        onPressed: () => context.push('/history'),
      ),
      const SizedBox(height: 12),
      ActionButton(
        'Về lộ trình học',
        secondary: true,
        onPressed: () {
          ref.invalidate(learningControllerProvider);
          context.go('/learning');
        },
      ),
    ]);
    return AppPage(
      title: 'Nhìn lại\nđể đi tiếp.',
      eyebrow: 'Đánh giá lại độc lập',
      back: true,
      children: children,
    );
  }

  Future<void> _confirm(
    BuildContext context,
    WidgetRef ref,
    ReassessmentScope scope,
    ReassessmentAction action,
  ) async {
    final provider = reassessmentControllerProvider(scope),
        snapshot = ref.read(provider),
        auth = ref.read(authSessionProvider),
        repo = ref.read(reassessmentRepositoryProvider),
        goal = ref.read(goalProvider);
    final accepted = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: Text(
          action == ReassessmentAction.complete
              ? 'Xác nhận nhiệm vụ đánh giá lại?'
              : action == ReassessmentAction.cancel
              ? 'Hủy phiên đánh giá lại?'
              : 'Kết thúc đánh giá khi đủ điều kiện?',
        ),
        content: const Text(
          'Máy chủ kiểm tra đúng phiên và điều kiện. Thao tác không tự kích hoạt lộ trình mới.',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Để sau'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: action == ReassessmentAction.cancel,
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (!context.mounted ||
        accepted != true ||
        !identical(snapshot, ref.read(provider)) ||
        !identical(auth, ref.read(authSessionProvider)) ||
        !identical(repo, ref.read(reassessmentRepositoryProvider)) ||
        !identical(goal, ref.read(goalProvider))) {
      return;
    }
    await ref.read(provider.notifier).act(action);
  }
}
