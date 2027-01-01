import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../assessment/presentation/assessment_screen.dart'
    show GoalContextCard;
import '../../auth/auth_providers.dart';
import '../../career/career.dart';
import '../domain/learning_plan.dart';
import '../learning_providers.dart';
import 'learning_controller.dart';
import 'learning_intro_card.dart';

const _gap = SizedBox(height: AppSpacing.md);
const _gapLg = SizedBox(height: AppSpacing.lg);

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

StatusTone planTone(String status) => switch (status) {
  'DRAFT' => StatusTone.accent,
  'ACTIVE' || 'COMPLETED' => StatusTone.success,
  _ => StatusTone.neutral,
};
StatusTone taskTone(String status) => switch (status) {
  'COMPLETED' => StatusTone.success,
  'IN_PROGRESS' => StatusTone.accent,
  _ => StatusTone.neutral,
};
StatusTone _jobTone(String status) => switch (status) {
  'QUEUED' => StatusTone.info,
  'RUNNING' => StatusTone.accent,
  'SUCCEEDED' => StatusTone.success,
  'FALLBACK' => StatusTone.warning,
  'FAILED' => StatusTone.error,
  _ => StatusTone.neutral,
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
    Future<void> refresh() async {
      ref.invalidate(goalRefreshProvider);
      await controller.refresh();
    }

    final children = <Widget>[];
    if (sync.isLoading || view.loading) {
      children.add(const Center(child: CupertinoActivityIndicator()));
    } else if (sync.hasError) {
      children.add(
        const Notice(
          'Chưa xác minh được mục tiêu hiện tại. Tải lại trước khi tiếp tục.',
          tone: NoticeTone.error,
        ),
      );
    } else if (goal == null) {
      children.addAll([
        const Notice('Chọn mục tiêu nghề nghiệp trước khi xem lộ trình.'),
        _gapLg,
        ActionButton('Chọn mục tiêu', onPressed: () => context.push('/goal')),
      ]);
    } else if (sourceMismatch) {
      children.addAll([
        const Notice(
          'Liên kết này thuộc mục tiêu hoặc kết quả đánh giá trước. Không tạo lộ trình từ bằng chứng đã thay đổi.',
          tone: NoticeTone.warning,
        ),
        _gapLg,
        ActionButton(
          'Xem không gian học hiện tại',
          onPressed: () => context.go(agent ? '/ai' : '/learning'),
        ),
      ]);
    } else {
      children.addAll([
        GoalContextCard(
          kicker: agent ? 'Phạm vi trợ lý AI' : 'Mục tiêu học tập',
          goal: goal,
        ),
        _gapLg,
      ]);
      if (view.busy) {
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
            'Chưa xác nhận được thao tác vừa gửi. Thử lại giữ nguyên yêu cầu; mở app hoặc tải lại không tự gửi thêm.',
            tone: NoticeTone.warning,
          ),
          _gap,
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
          _gapLg,
        ]);
      }
      if (b != null) {
        final ready = b.readiness.ready;
        children.addAll([
          if (!ready && (b.active != null || b.selected?.status == 'DRAFT'))
            Notice(learningMessage(b.readiness.code), tone: NoticeTone.warning),
          _gap,
        ]);
        if (b.job != null) {
          final job = b.job!;
          children.addAll([
            const SectionTitle('Yêu cầu AI'),
            PaperCard(
              padding: AppSpacing.lg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusBadge(switch (job.status) {
                        'QUEUED' => 'Đang chờ xử lý',
                        'RUNNING' => 'Đang xây dựng bản nháp',
                        'SUCCEEDED' => 'Đã xử lý yêu cầu',
                        'FALLBACK' => 'Phương án thay thế',
                        'FAILED' => 'Chưa thể tạo bản nháp',
                        _ => 'Chưa có trạng thái',
                      }, tone: _jobTone(job.status)),
                    ],
                  ),
                  _gap,
                  CupertinoExpansionTile(
                    key: ValueKey('learning-job-details-${job.id}'),
                    title: Text(
                      'Chi tiết yêu cầu',
                      style: AppTypography.bodyStrong(context),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Mã yêu cầu: ${job.id}',
                          style: AppTypography.tabular(
                            AppTypography.caption(context),
                          ),
                        ),
                        if (view.checkpoint.assessmentId != null)
                          Text(
                            'Đánh giá đã ghim: ${view.checkpoint.assessmentId}',
                            style: AppTypography.tabular(
                              AppTypography.caption(context),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (job.running) ...[
                    const SizedBox(height: AppSpacing.sm),
                    const MutedText(
                      'Bạn có thể rời màn hình rồi quay lại kiểm tra. Không cần gửi yêu cầu khác.',
                    ),
                  ],
                  if (job.errorCode != null) ...[
                    _gap,
                    Notice(
                      learningMessage(job.errorCode),
                      tone: NoticeTone.error,
                    ),
                  ],
                  if (job.status == 'FALLBACK') ...[
                    _gap,
                    const Notice(
                      'Đây không phải lộ trình cá nhân hóa đã được tạo thành công. Không kích hoạt nội dung thay thế như bản nháp cá nhân hóa.',
                      tone: NoticeTone.warning,
                    ),
                  ],
                  if (job.status == 'SUCCEEDED' && !job.hasDraft) ...[
                    _gap,
                    const Notice(
                      'Kết quả hiện không còn đủ điều kiện sử dụng như bản nháp. Hãy tải lại bằng chứng và nguồn.',
                      tone: NoticeTone.warning,
                    ),
                  ],
                ],
              ),
            ),
            _gap,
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
          if (agent) children.add(const SectionTitle('Lộ trình đang học'));
          children.add(
            agent
                ? LinkRow(
                    icon: CupertinoIcons.book,
                    title: 'Lộ trình phiên bản ${active.version}',
                    subtitle:
                        '${planStatus(active.status)} · Xem nhiệm vụ và tiến độ',
                    onTap: () => context.go('/learning'),
                  )
                : _PlanCard(plan: active, names: b.names),
          );
          if (adjustmentEvidence(active) != null) {
            children.addAll([
              _gap,
              const Notice(
                'Nhiệm vụ đánh giá lại đã được xác nhận. Bạn có thể yêu cầu bản nháp điều chỉnh; lộ trình hiện tại chỉ được thay thế khi bạn xác nhận bản mới.',
                tone: NoticeTone.success,
              ),
              _gap,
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
              _gap,
              Notice(
                learningMessage(active.unavailableReason),
                tone: NoticeTone.warning,
              ),
              _gap,
              Notice(learningMessage(b.recovery?.code)),
              _gap,
              const MutedText(
                'Lộ trình cũ vẫn được giữ trong lịch sử. Bản thay thế không tự kích hoạt và không tự chuyển tiến độ cũ.',
              ),
              _gap,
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
              _gapLg,
              PaperCard(
                color: AppColors.paper,
                borderColor: AppColors.borderStrong,
                padding: AppSpacing.lg,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Kicker('Xác nhận của người học'),
                    _gap,
                    const MutedText(
                      'Chỉ khi bạn xác nhận, bản nháp mới trở thành lộ trình đang học và thay thế phiên bản cũ, nếu có.',
                    ),
                    _gapLg,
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
                    _gap,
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
                  ],
                ),
              ),
            ]);
          }
        }
        if (active == null && selected?.status != 'DRAFT') {
          children.addAll([
            LearningIntroCard(
              ready: b.readiness.ready,
              message: learningMessage(b.readiness.code),
              onAssessment:
                  !disabled &&
                      !b.readiness.ready &&
                      const {
                        'assessment_required',
                        'assessment_evidence_unavailable',
                        'new_assessment_required',
                      }.contains(b.readiness.code)
                  ? () => context.go('/assessment')
                  : null,
              onGenerate:
                  disabled ||
                      !b.readiness.ready ||
                      b.job?.running == true ||
                      (b.job?.hasDraft == true && selected?.runId != b.job?.id)
                  ? null
                  : () => controller.generate(),
            ),
          ]);
        }
        children.add(
          CupertinoExpansionTile(
            key: ValueKey('learning-history-${goal.id}'),
            title: Text(
              'Các phiên bản lộ trình',
              style: AppTypography.bodyStrong(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (b.history.isEmpty)
                  const MutedText('Chưa có phiên bản lộ trình nào.'),
                for (final item in b.history) ...[
                  PaperCard(
                    padding: AppSpacing.lg,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Phiên bản ${item.version}',
                              style: AppTypography.bodyStrong(context),
                            ),
                            StatusBadge(
                              planStatus(item.status),
                              tone: planTone(item.status),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Bằng chứng: ${item.assessmentId}',
                          style: AppTypography.tabular(
                            AppTypography.caption(context),
                          ),
                        ),
                        _gap,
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
                  _gap,
                ],
                if (view.more)
                  ActionButton(
                    'Tải thêm phiên bản',
                    secondary: true,
                    onPressed: disabled ? null : controller.moreHistory,
                  ),
              ],
            ),
          ),
        );
        children.addAll([
          _gapLg,
          const MutedText(
            'Hoàn thành việc học không đồng nghĩa đã đạt năng lực. Kết quả đánh giá được đo riêng.',
          ),
          _gapLg,
          ActionButton(
            'Xem hồ sơ năng lực',
            secondary: true,
            onPressed: () => context.push('/competency'),
          ),
        ]);
      }
    }
    if (sync.hasError || view.error != null || view.needsSync) {
      children.addAll([
        const Hairline(space: AppSpacing.xl),
        ActionButton(
          'Tải lại trạng thái học',
          secondary: true,
          onPressed: sync.isLoading || view.busy || view.loading
              ? null
              : refresh,
        ),
      ]);
    }
    return AppPage(
      title: agent ? 'Trợ lý học tập' : 'Lộ trình học',
      onRefresh: sync.isLoading || view.busy || view.loading ? null : refresh,
      compact: true,
      subtitle: agent
          ? 'Đề xuất việc học từ bằng chứng và nguồn tham khảo. Bạn luôn là người xác nhận lộ trình.'
          : null,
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
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PaperCard(
        padding: AppSpacing.lg,
        borderColor: plan.status == 'DRAFT'
            ? AppColors.choiceSelectedBorder
            : AppColors.line,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Phiên bản ${plan.version}',
                  style: AppTypography.cardTitle(context),
                ),
                StatusBadge(
                  planStatus(plan.status),
                  tone: planTone(plan.status),
                ),
              ],
            ),
            if (plan.status != 'ACTIVE') ...[
              _gap,
              Text(plan.summary, style: AppTypography.body(context)),
            ],
            _gap,
            CupertinoExpansionTile(
              title: Text(
                'Thông tin phiên bản',
                style: AppTypography.bodyStrong(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (plan.status == 'ACTIVE') ...[
                    Text(plan.summary, style: AppTypography.body(context)),
                    _gap,
                  ],
                  Text(
                    'Mã lộ trình: ${plan.id}',
                    style: AppTypography.tabular(
                      AppTypography.caption(context),
                    ),
                  ),
                  Text(
                    'Dựa trên đánh giá: ${plan.assessmentId}',
                    style: AppTypography.tabular(
                      AppTypography.caption(context),
                    ),
                  ),
                ],
              ),
            ),
            if (!plan.usable) ...[
              _gap,
              const Notice(
                'Nội dung lịch sử chưa đủ điều kiện sử dụng hiện tại. Không dùng các nhiệm vụ dưới đây như chỉ dẫn đang có hiệu lực.',
                tone: NoticeTone.warning,
              ),
            ],
          ],
        ),
      ),
      if (plan.tasks.isNotEmpty) const SectionTitle('Các bước học'),
      for (final (index, task) in plan.tasks.indexed) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label: 'Bước ${index + 1}: ${taskStatus(task.status)}',
              child: Container(
                key: ValueKey('learning-step-${task.id}'),
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.resolve(
                    context,
                    task.status == 'COMPLETED'
                        ? AppColors.successSurface
                        : AppColors.tint,
                  ),
                ),
                child: ExcludeSemantics(
                  child: task.status == 'COMPLETED'
                      ? Icon(
                          CupertinoIcons.check_mark,
                          size: 15,
                          color: AppColors.resolve(context, AppColors.success),
                        )
                      : Text(
                          '${index + 1}',
                          style: AppTypography.caption(context),
                        ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: plan.status == 'ACTIVE' && task.status == 'COMPLETED'
                  ? CupertinoExpansionTile(
                      key: ValueKey('completed-task-${task.id}'),
                      title: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            task.title,
                            style: AppTypography.bodyStrong(context),
                          ),
                          Text(
                            taskStatus(task.status),
                            style: AppTypography.caption(context),
                          ),
                        ],
                      ),
                      child: _TaskCard(
                        index: index,
                        plan: plan,
                        task: task,
                        names: names,
                      ),
                    )
                  : _TaskCard(
                      index: index,
                      plan: plan,
                      task: task,
                      names: names,
                    ),
            ),
          ],
        ),
        if (index < plan.tasks.length - 1)
          Padding(
            padding: const EdgeInsets.only(left: 13, top: 8, bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 2,
                height: 16,
                color: AppColors.resolve(context, AppColors.line),
              ),
            ),
          )
        else
          _gap,
      ],
    ],
  );
}

class _TaskCard extends ConsumerWidget {
  const _TaskCard({
    required this.index,
    required this.plan,
    required this.task,
    required this.names,
  });
  final int index;
  final LearningPlan plan;
  final LearningTask task;
  final Map<String, String> names;
  @override
  Widget build(BuildContext context, WidgetRef ref) => PaperCard(
    padding: AppSpacing.lg,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StatusBadge(taskStatus(task.status), tone: taskTone(task.status)),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '${names[task.skillId] ?? 'Kỹ năng chưa xác minh'} · ${switch (task.type) {
            'STUDY' => 'Đọc và tìm hiểu',
            'PRACTICE' => 'Luyện tập',
            'REASSESS' => 'Đánh giá lại',
            _ => 'Nhiệm vụ',
          }}',
          style: AppTypography.caption(context),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(task.title, style: AppTypography.cardTitle(context)),
        const SizedBox(height: AppSpacing.sm),
        Text(task.content, style: AppTypography.body(context)),
        _gap,
        Text(
          'Tiêu chí hoàn thành: ${task.criteria}',
          style: AppTypography.bodyStrong(context),
        ),
        if (task.carriedFromId != null) ...[
          const SizedBox(height: AppSpacing.sm),
          const MutedText(
            'Tiến độ kế thừa từ nhiệm vụ trước đã được máy chủ xác nhận.',
          ),
        ],
        if (plan.status == 'ACTIVE' && task.type == 'PRACTICE') ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Đã ghi nhận: ${task.answered} lượt luyện tập · ${task.qualifying} lượt đủ tiêu chí · ${task.correct} lượt đúng',
            style: AppTypography.tabular(AppTypography.caption(context)),
          ),
        ],
        CupertinoExpansionTile(
          key: ValueKey('task-details-${task.id}'),
          title: Text(
            'Lý do & nguồn (${task.sources.length})',
            style: AppTypography.bodyStrong(context),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Mục đích: ${task.reason}',
                style: AppTypography.body(context),
              ),
              if (task.sources.isEmpty)
                const MutedText('Chưa có trích dẫn nguồn để hiển thị.'),
              for (final source in task.sources) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(source.locator, style: AppTypography.bodyStrong(context)),
                MutedText('Phiên bản nguồn: ${source.versionId}'),
                MutedText('Trích đoạn: ${source.chunkId}'),
              ],
            ],
          ),
        ),
        if ({'ACTIVE', 'COMPLETED', 'SUPERSEDED'}.contains(plan.status)) ...[
          _gapLg,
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
                    if (task.type == 'REASSESS') 'baseline': plan.assessmentId,
                  },
                ).toString(),
              );
              if (context.mounted) ref.invalidate(learningControllerProvider);
            },
          ),
        ],
      ],
    ),
  );
}
