import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../auth/auth_providers.dart';
import '../../career/career.dart';
import '../../learning/presentation/learning_controller.dart';
import '../../learning/presentation/learning_screen.dart'
    show taskStatus, taskTone;
import '../domain/reassessment.dart';
import '../reassessment_providers.dart';
import 'assessment_screen.dart'
    show AssessmentQuestionCard, AssessmentResultsCard, SessionHeader;
import 'comparison_card.dart';
import 'reassessment_controller.dart';

const _gap = SizedBox(height: AppSpacing.md);
const _gapLg = SizedBox(height: AppSpacing.lg);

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
          tone: NoticeTone.error,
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
        children.addAll([
          const Center(child: CupertinoActivityIndicator()),
          _gap,
        ]);
      }
      if (view.error != null) {
        children.addAll([Notice(view.error!, tone: NoticeTone.error), _gap]);
      }
      if (view.checkpoint.pending != null) {
        children.addAll([
          const Notice(
            'Có yêu cầu chưa xác nhận được kết quả. Thử lại giữ nguyên yêu cầu; không mở một bài khác để thay thế.',
            tone: NoticeTone.warning,
          ),
          _gap,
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
          _gapLg,
        ]);
      }
      if (b != null) {
        children.addAll([
          PaperCard(
            color: AppColors.paper,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Kicker('Cột mốc đánh giá lại'),
                    StatusBadge(
                      taskStatus(b.task.status),
                      tone: taskTone(b.task.status),
                    ),
                  ],
                ),
                _gap,
                Text(b.task.title, style: heading(20, context: context)),
                const SizedBox(height: AppSpacing.sm),
                Text(b.task.content, style: AppTypography.body(context)),
                _gap,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tiêu chí: ${b.task.criteria}',
                      style: AppTypography.bodyStrong(context)
                          .copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    const MutedText('Đối chiếu với bài đánh giá ban đầu.'),
                  ],
                ),
              ],
            ),
          ),
          _gapLg,
          const MutedText(
            'Đánh giá lại dùng câu hỏi độc lập. Luyện tập không thay thế bằng chứng năng lực.',
          ),
          _gap,
          PaperCard(
            padding: AppSpacing.lg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  b.task.status == 'COMPLETED' && b.task.reassessmentId != null
                      ? 'Đã xác nhận cột mốc'
                      : !b.plan.usable ||
                            b.plan.status != 'ACTIVE' ||
                            !b.prerequisitesMet ||
                            b.foreignSession
                      ? 'Cần hoàn tất trước khi đánh giá lại'
                      : b.record?.session.terminal == false
                      ? 'Đang đánh giá lại'
                      : b.ready
                      ? 'Sẵn sàng đánh giá lại'
                      : 'Chưa sẵn sàng đánh giá lại',
                  style: AppTypography.bodyStrong(context),
                ),
                _gap,
                if (!b.plan.usable || b.plan.status != 'ACTIVE')
                  const MutedText(
                    'Lộ trình không còn đang sử dụng được. Bạn vẫn có thể xem kết quả lịch sử; quay lại lộ trình để kiểm tra bước phục hồi.',
                  ),
                if (!b.prerequisitesMet)
                  const MutedText(
                    'Hãy hoàn thành các nhiệm vụ học bắt buộc và kiểm tra đúng lộ trình đang hoạt động trước khi đánh giá lại.',
                  ),
                if (b.foreignSession) ...[
                  const MutedText(
                    'Bạn có một phiên khác đang mở. Không thay phiên đó bằng đánh giá lại của nhiệm vụ này.',
                  ),
                  _gap,
                  ActionButton(
                    'Xem phiên đang mở',
                    secondary: true,
                    onPressed: () => context.push('/assessment'),
                  ),
                ],
                if (b.task.status == 'COMPLETED' &&
                    b.task.reassessmentId != null)
                  const MutedText(
                    'Máy chủ đã xác nhận nhiệm vụ đánh giá lại. Bạn có thể yêu cầu bản nháp điều chỉnh ở lộ trình; bản mới chỉ kích hoạt sau khi bạn xác nhận.',
                  )
                else if (b.plan.usable &&
                    b.plan.status == 'ACTIVE' &&
                    b.prerequisitesMet &&
                    !b.foreignSession)
                  MutedText(reassessmentMessage(b.readinessCode)),
              ],
            ),
          ),
        ]);
        final record = b.record, s = record?.session;
        if (record != null) {
          children.addAll([
            const Hairline(space: AppSpacing.xl),
            const MutedText('Phiên đánh giá lại đã xác minh đúng bài gốc'),
            _gap,
          ]);
          if (s!.terminal) {
            children.add(AssessmentResultsCard(session: s, names: b.names));
            if (record.comparison != null) {
              children.add(
                ComparisonCard(comparison: record.comparison!, names: b.names),
              );
            }
            if (record.comparisonCode != null) {
              children.addAll([
                _gap,
                Notice(
                  reassessmentMessage(record.comparisonCode),
                  tone: NoticeTone.warning,
                ),
              ]);
            }
            if (s.status == 'COMPLETED') {
              children.addAll([
                _gapLg,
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
                const SizedBox(height: AppSpacing.sm),
                const MutedText(
                  'Kết quả có thể hợp lệ để đo năng lực nhưng chưa đủ điều kiện cho nhiệm vụ học này. Thời điểm và bằng chứng do máy chủ kiểm tra.',
                ),
                _gap,
                ActionButton(
                  'Xem hồ sơ năng lực hiện tại',
                  secondary: true,
                  onPressed: () => context.push('/competency'),
                ),
              ]);
            }
          } else {
            children.addAll([
              SessionHeader(
                openLabel: 'Đang đánh giá lại',
                paused: s.status == 'PAUSED',
                answered: s.answeredCount,
              ),
              _gapLg,
            ]);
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
            final lifecycle = [
              (ReassessmentAction.pause, 'Tạm dừng đánh giá lại'),
              (ReassessmentAction.resume, 'Tiếp tục đánh giá lại'),
              (ReassessmentAction.next, 'Nhận câu đánh giá tiếp theo'),
              (ReassessmentAction.finish, 'Kết thúc khi đủ điều kiện'),
              (ReassessmentAction.cancel, 'Hủy phiên đánh giá lại'),
            ].where((entry) => controller.allowed(b, entry.$1));
            if (lifecycle.isNotEmpty) {
              children.addAll([
                const Hairline(space: AppSpacing.xl),
                const Kicker('Điều khiển phiên'),
                _gap,
              ]);
            }
            for (final entry in lifecycle) {
              children.addAll([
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
                const SizedBox(height: AppSpacing.sm),
              ]);
            }
          }
        }
        if (s == null || s.terminal) {
          children.addAll([
            _gapLg,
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
            _gapLg,
            ActionButton(
              'Về lộ trình để điều chỉnh',
              onPressed: () {
                ref.invalidate(learningControllerProvider);
                context.go('/learning');
              },
            ),
          ]);
        }
        final previous = b.history
            .where(
              (r) => r.mode == 'REASSESS' && r.baselineId == scope.baselineId,
            )
            .toList();
        if (previous.isNotEmpty) {
          children.add(const SectionTitle('Các lần đánh giá lại cùng bài gốc'));
        }
        for (final row in previous) {
          children.addAll([
            ActionButton(
              'Xem đánh giá lại ngày ${row.createdAt.day}/${row.createdAt.month}/${row.createdAt.year}',
              key: ValueKey('reassessment-history-${row.id}'),
              secondary: true,
              onPressed: disabled ? null : () => controller.select(row.id),
            ),
            const SizedBox(height: AppSpacing.sm),
          ]);
        }
      }
      children.addAll([
        const Hairline(space: AppSpacing.xl),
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
      _gap,
      ActionButton(
        'Lịch sử đánh giá',
        secondary: true,
        onPressed: () => context.push('/history'),
      ),
      _gap,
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
      title: 'Đánh giá lại',
      compact: true,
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
