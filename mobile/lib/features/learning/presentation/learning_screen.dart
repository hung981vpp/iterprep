import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/widgets.dart';
import '../../auth/auth_providers.dart';
import '../../career/career.dart';
import '../domain/learning_plan.dart';
import '../learning_providers.dart';
import 'learning_controller.dart';

String planStatus(String status) => switch (status) {
  'DRAFT' => 'Bản nháp',
  'ACTIVE' => 'Đang học',
  'COMPLETED' => 'Đã hoàn thành',
  'REJECTED' => 'Đã từ chối',
  'SUPERSEDED' => 'Đã được thay thế',
  _ => 'Trạng thái chưa hỗ trợ',
};
String taskStatus(String status) => switch (status) {
  'COMPLETED' => 'Đã hoàn thành',
  'IN_PROGRESS' => 'Đang thực hiện',
  'PENDING' => 'Chưa bắt đầu',
  'SKIPPED' => 'Đã bỏ qua',
  _ => 'Chưa có trạng thái',
};

class LearningScreen extends ConsumerWidget {
  const LearningScreen({
    super.key,
    this.sourceGoal,
    this.sourceAssessment,
    this.agent = false,
  });
  final String? sourceGoal, sourceAssessment;
  final bool agent;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(authSessionProvider);
    final sync = ref.watch(goalRefreshProvider), goal = ref.watch(goalProvider);
    final view = ref.watch(learningControllerProvider);
    final controller = ref.read(learningControllerProvider.notifier);
    final b = view.bundle;
    final disabled =
        sync.isLoading ||
        sync.hasError ||
        view.loading ||
        view.busy ||
        view.needsSync ||
        view.checkpoint.pending != null;
    final sourceMismatch =
        (sourceGoal != null && sourceGoal != goal?.id) ||
        (sourceAssessment != null &&
            b != null &&
            b.readiness.assessmentId != sourceAssessment);
    void refresh() {
      ref.invalidate(goalRefreshProvider);
      controller.refresh();
    }

    final children = <Widget>[];
    if (sync.isLoading || view.loading) {
      children.add(const Center(child: CupertinoActivityIndicator()));
    } else if (sync.hasError) {
      children.add(
        const Notice(
          'Chưa xác minh được mục tiêu hiện tại. Tải lại trước khi tiếp tục.',
        ),
      );
    } else if (goal == null) {
      children.addAll([
        const Notice('Chọn mục tiêu nghề nghiệp trước khi xem lộ trình.'),
        const SizedBox(height: 16),
        ActionButton('Chọn mục tiêu', onPressed: () => context.push('/goal')),
      ]);
    } else if (sourceMismatch) {
      children.addAll([
        const Notice(
          'Liên kết này thuộc mục tiêu hoặc kết quả đánh giá trước. Không tạo lộ trình từ bằng chứng đã thay đổi.',
        ),
        const SizedBox(height: 16),
        ActionButton(
          'Xem không gian học hiện tại',
          onPressed: () => context.go(agent ? '/ai' : '/learning'),
        ),
      ]);
    } else {
      children.addAll([
        PaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                goal.role,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              MutedText('${goal.level} · ${goal.technology}'),
            ],
          ),
        ),
        const SizedBox(height: 18),
      ]);
      if (view.busy) {
        children.addAll([
          const Center(child: CupertinoActivityIndicator()),
          const SizedBox(height: 12),
        ]);
      }
      if (view.error != null) {
        children.addAll([Notice(view.error!), const SizedBox(height: 12)]);
      }
      if (view.checkpoint.pending != null) {
        children.addAll([
          const Notice(
            'Chưa xác nhận được thao tác vừa gửi. Thử lại giữ nguyên yêu cầu; mở app hoặc tải lại không tự gửi thêm.',
          ),
          const SizedBox(height: 12),
          ActionButton(
            view.checkpoint.attempts >= 3
                ? 'Đã đạt giới hạn 3 lần gửi'
                : 'Thử lại yêu cầu đang chờ',
            onPressed:
                view.busy ||
                    view.loading ||
                    view.needsSync ||
                    view.checkpoint.attempts >= 3
                ? null
                : controller.retry,
          ),
          const SizedBox(height: 18),
        ]);
      }
      if (b != null) {
        children.addAll([
          Notice(learningMessage(b.readiness.code)),
          const SizedBox(height: 12),
        ]);
        if (b.readiness.assessmentId != null) {
          children.add(
            MutedText('Bằng chứng đánh giá: ${b.readiness.assessmentId}'),
          );
        }
        if (b.job != null) {
          final job = b.job!;
          children.addAll([
            const SectionTitle('Yêu cầu AI'),
            PaperCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(switch (job.status) {
                    'QUEUED' => 'Đang chờ xử lý',
                    'RUNNING' => 'Đang xây dựng bản nháp',
                    'SUCCEEDED' => 'Đã xử lý yêu cầu',
                    'FALLBACK' => 'Phương án thay thế',
                    'FAILED' => 'Chưa thể tạo bản nháp',
                    _ => 'Chưa có trạng thái',
                  }, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  MutedText('Mã yêu cầu: ${job.id}'),
                  if (view.checkpoint.assessmentId != null)
                    MutedText(
                      'Đánh giá đã ghim: ${view.checkpoint.assessmentId}',
                    ),
                  if (job.running)
                    const MutedText(
                      'Bạn có thể rời màn hình rồi quay lại kiểm tra. Không cần gửi yêu cầu khác.',
                    ),
                  if (job.errorCode != null) ...[
                    const SizedBox(height: 10),
                    Text(learningMessage(job.errorCode)),
                  ],
                  if (job.status == 'FALLBACK')
                    const Text(
                      'Đây không phải lộ trình cá nhân hóa đã được tạo thành công. Không kích hoạt nội dung thay thế như bản nháp cá nhân hóa.',
                    ),
                  if (job.status == 'SUCCEEDED' && !job.hasDraft)
                    const Text(
                      'Kết quả hiện không còn đủ điều kiện sử dụng như bản nháp. Hãy tải lại bằng chứng và nguồn.',
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ]);
          if (job.hasDraft && b.selected?.runId != job.id) {
            children.add(
              ActionButton(
                'Mở bản nháp đã tạo',
                onPressed: disabled ? null : controller.materialize,
              ),
            );
          }
        }
        final active = b.active, selected = b.selected;
        if (active != null) {
          children.add(const SectionTitle('Lộ trình đang học'));
          children.add(_PlanCard(plan: active, names: b.names));
          if (adjustmentEvidence(active) != null) {
            children.addAll([
              const SizedBox(height: 12),
              const Notice(
                'Nhiệm vụ đánh giá lại đã được xác nhận. Bạn có thể yêu cầu bản nháp điều chỉnh; lộ trình hiện tại chỉ được thay thế khi bạn xác nhận bản mới.',
              ),
              ActionButton(
                'Yêu cầu điều chỉnh lộ trình',
                onPressed:
                    disabled ||
                        b.job?.running == true ||
                        selected?.status == 'DRAFT' ||
                        (b.job?.hasDraft == true &&
                            selected?.runId != b.job?.id)
                    ? null
                    : controller.adjust,
              ),
            ]);
          }

          if (!active.usable) {
            children.addAll([
              const SizedBox(height: 12),
              Notice(learningMessage(active.unavailableReason)),
              const SizedBox(height: 10),
              Notice(learningMessage(b.recovery?.code)),
              const SizedBox(height: 12),
              const MutedText(
                'Lộ trình cũ vẫn được giữ trong lịch sử. Bản thay thế không tự kích hoạt và không tự chuyển tiến độ cũ.',
              ),
              const SizedBox(height: 12),
              ActionButton(
                'Yêu cầu bản nháp thay thế',
                onPressed:
                    disabled ||
                        b.recovery?.ready != true ||
                        b.job?.running == true ||
                        selected?.status == 'DRAFT'
                    ? null
                    : () => controller.generate(replacement: true),
              ),
            ]);
          }
        }
        if (selected != null && selected.id != active?.id) {
          children.add(
            SectionTitle(
              selected.status == 'DRAFT'
                  ? 'Bản nháp để bạn xem xét'
                  : 'Lịch sử lộ trình',
            ),
          );
          children.add(_PlanCard(plan: selected, names: b.names));
          if (selected.status == 'DRAFT') {
            children.addAll([
              const SizedBox(height: 12),
              const Notice(
                'Chỉ khi bạn xác nhận, bản nháp này mới trở thành lộ trình đang học. Nếu có lộ trình cũ, server sẽ thay thế trong cùng giao dịch.',
              ),
              const SizedBox(height: 12),
              ActionButton(
                'Xác nhận lộ trình',
                onPressed: disabled || !selected.usable
                    ? null
                    : () => _confirm(
                        context,
                        ref,
                        selected,
                        LearningCommand.confirm,
                      ),
              ),
              const SizedBox(height: 10),
              ActionButton(
                'Từ chối bản nháp',
                secondary: true,
                onPressed: disabled
                    ? null
                    : () => _confirm(
                        context,
                        ref,
                        selected,
                        LearningCommand.reject,
                      ),
              ),
            ]);
          }
        }
        if (active == null && selected?.status != 'DRAFT') {
          children.addAll([
            const SectionTitle('Bước học tiếp theo'),
            const Notice(
              'AI đề xuất mục tiêu học, nhiệm vụ và nguồn tham khảo từ bằng chứng đủ điều kiện. Bạn xem và xác nhận trước khi học.',
            ),
            const SizedBox(height: 16),
            ActionButton(
              'Yêu cầu tạo lộ trình AI',
              onPressed:
                  disabled ||
                      !b.readiness.ready ||
                      b.job?.running == true ||
                      (b.job?.hasDraft == true && selected?.runId != b.job?.id)
                  ? null
                  : () => controller.generate(),
            ),
          ]);
        }
        children.addAll([
          const SectionTitle('Các phiên bản lộ trình'),
          if (b.history.isEmpty)
            const MutedText('Chưa có phiên bản lộ trình nào.'),
          for (final item in b.history) ...[
            PaperCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Phiên bản ${item.version} · ${planStatus(item.status)}',
                  ),
                  const SizedBox(height: 8),
                  MutedText('Bằng chứng: ${item.assessmentId}'),
                  const SizedBox(height: 10),
                  ActionButton(
                    'Xem phiên bản ${item.version}',
                    secondary: true,
                    onPressed: disabled
                        ? null
                        : () => controller.selectPlan(item.id),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (view.more)
            ActionButton(
              'Tải thêm phiên bản',
              secondary: true,
              onPressed: disabled ? null : controller.moreHistory,
            ),
        ]);
        children.addAll([
          const SizedBox(height: 16),
          const MutedText(
            'Tiến độ lấy từ server. Hoàn thành nhiệm vụ học không đồng nghĩa đã đạt năng lực; kết quả đánh giá vẫn được đo riêng.',
          ),
          const SizedBox(height: 16),
          ActionButton(
            'Xem hồ sơ năng lực',
            secondary: true,
            onPressed: () => context.push('/competency'),
          ),
        ]);
      }
    }
    children.addAll([
      const SizedBox(height: 20),
      ActionButton(
        'Tải lại trạng thái học',
        secondary: true,
        onPressed: sync.isLoading || view.busy || view.loading ? null : refresh,
      ),
    ]);
    return AppPage(
      title: agent
          ? 'Lộ trình có nguồn,\nbạn là người quyết định.'
          : 'Từng chút một,\nvững vàng hơn.',
      eyebrow: agent ? 'Trợ lý học tập AI' : 'Không gian học',
      subtitle: 'Từ bằng chứng đến việc học cụ thể, theo nhịp của bạn.',
      children: children,
    );
  }

  Future<void> _confirm(
    BuildContext context,
    WidgetRef ref,
    LearningPlan plan,
    LearningCommand action,
  ) async {
    final repo = ref.read(learningRepositoryProvider),
        auth = ref.read(authSessionProvider),
        goal = ref.read(goalProvider);
    final selected = ref.read(learningControllerProvider).bundle?.selected;
    if (selected?.id != plan.id ||
        selected?.version != plan.version ||
        (action == LearningCommand.confirm && !plan.usable)) {
      return;
    }
    final accepted = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: Text(
          action == LearningCommand.confirm
              ? 'Xác nhận lộ trình này?'
              : 'Từ chối bản nháp?',
        ),
        content: Text(
          'Phiên bản ${plan.version}. ${action == LearningCommand.confirm ? 'Bạn đồng ý bắt đầu học theo bản nháp đang xem.' : 'Bản nháp vẫn được lưu trong lịch sử.'}',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Quay lại'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: action == LearningCommand.reject,
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(
              action == LearningCommand.confirm
                  ? 'Đồng ý kích hoạt'
                  : 'Đồng ý từ chối',
            ),
          ),
        ],
      ),
    );
    if (accepted != true ||
        !context.mounted ||
        !identical(repo, ref.read(learningRepositoryProvider)) ||
        !identical(auth, ref.read(authSessionProvider)) ||
        !identical(goal, ref.read(goalProvider))) {
      return;
    }
    final current = ref.read(learningControllerProvider);
    if (current.loading ||
        current.busy ||
        current.bundle?.selected?.id != plan.id ||
        current.bundle?.selected?.version != plan.version) {
      return;
    }
    await ref
        .read(learningControllerProvider.notifier)
        .transition(plan.id, plan.version, action);
  }
}

class _PlanCard extends ConsumerWidget {
  const _PlanCard({required this.plan, required this.names});
  final LearningPlan plan;
  final Map<String, String> names;
  @override
  Widget build(BuildContext context, WidgetRef ref) => PaperCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Phiên bản ${plan.version} · ${planStatus(plan.status)}',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Text(plan.summary),
        const SizedBox(height: 10),
        MutedText('Mã lộ trình: ${plan.id}'),
        MutedText('Dựa trên đánh giá: ${plan.assessmentId}'),
        if (!plan.usable) ...[
          const SizedBox(height: 12),
          const Notice(
            'Nội dung lịch sử chưa đủ điều kiện sử dụng hiện tại. Không dùng các nhiệm vụ dưới đây như chỉ dẫn đang có hiệu lực.',
          ),
        ],
        for (final task in plan.tasks) ...[
          const SizedBox(height: 24),
          Text(
            task.title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          MutedText(
            '${names[task.skillId] ?? 'Kỹ năng chưa xác minh'} · ${switch (task.type) {
              'STUDY' => 'Đọc và tìm hiểu',
              'PRACTICE' => 'Luyện tập',
              'REASSESS' => 'Đánh giá lại',
              _ => 'Nhiệm vụ',
            }}',
          ),
          const SizedBox(height: 8),
          Text(task.content),
          if (task.carriedFromId != null)
            const MutedText(
              'Tiến độ kế thừa từ nhiệm vụ trước đã được máy chủ xác nhận.',
            ),
          const SizedBox(height: 10),
          Text('Mục đích: ${task.reason}'),
          const SizedBox(height: 10),
          Text('Tiêu chí hoàn thành: ${task.criteria}'),
          const SizedBox(height: 8),
          MutedText(taskStatus(task.status)),
          if (plan.status == 'ACTIVE' && task.type == 'PRACTICE') ...[
            const SizedBox(height: 8),
            MutedText(
              'Server ghi nhận: ${task.answered} lượt luyện tập · ${task.qualifying} lượt đủ tiêu chí · ${task.correct} lượt đúng',
            ),
          ],
          if ({'ACTIVE', 'COMPLETED', 'SUPERSEDED'}.contains(plan.status)) ...[
            const SizedBox(height: 12),
            ActionButton(
              plan.status != 'ACTIVE'
                  ? 'Xem lịch sử nhiệm vụ'
                  : task.type == 'REASSESS'
                  ? 'Xem bước đánh giá lại'
                  : 'Mở nhiệm vụ học',
              secondary: true,
              onPressed: () async {
                await context.push(
                  Uri(
                    path: task.type == 'REASSESS'
                        ? '/reassessment/${plan.id}/${task.id}'
                        : '/practice/${plan.id}/${task.id}',
                    queryParameters: {
                      'goal': plan.goalId,
                      if (task.type == 'REASSESS')
                        'baseline': plan.assessmentId,
                    },
                  ).toString(),
                );
                if (context.mounted) ref.invalidate(learningControllerProvider);
              },
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Nguồn tham khảo',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          if (task.sources.isEmpty)
            const MutedText('Chưa có trích dẫn nguồn để hiển thị.'),
          for (final source in task.sources) ...[
            const SizedBox(height: 8),
            Text(source.locator),
            MutedText('Phiên bản nguồn: ${source.versionId}'),
            MutedText('Trích đoạn: ${source.chunkId}'),
          ],
        ],
      ],
    ),
  );
}
