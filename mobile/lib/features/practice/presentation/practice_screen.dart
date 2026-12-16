import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../auth/auth_providers.dart';
import '../../career/career.dart';
import '../../learning/presentation/learning_screen.dart' show taskStatus;
import '../domain/practice.dart';
import '../practice_providers.dart';
import 'practice_controller.dart';

class PracticeScreen extends ConsumerStatefulWidget {
  const PracticeScreen({
    super.key,
    required this.planId,
    required this.taskId,
    this.sourceGoal,
  });
  final String planId, taskId;
  final String? sourceGoal;
  @override
  ConsumerState<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends ConsumerState<PracticeScreen> {
  PracticeDifficulty difficulty = PracticeDifficulty.standard;
  @override
  Widget build(BuildContext context) {
    ref.watch(authSessionProvider);
    final sync = ref.watch(goalRefreshProvider), goal = ref.watch(goalProvider);
    final children = <Widget>[];
    if (sync.isLoading) {
      children.add(const Center(child: CupertinoActivityIndicator()));
    } else if (sync.hasError) {
      children.add(
        const Notice(
          'Chưa xác minh được mục tiêu hiện tại. Không tiếp tục luyện tập từ dữ liệu cũ.',
        ),
      );
    } else if (goal == null ||
        (widget.sourceGoal != null && widget.sourceGoal != goal.id)) {
      children.addAll([
        const Notice(
          'Nhiệm vụ thuộc mục tiêu khác hoặc bạn chưa chọn mục tiêu hiện tại.',
        ),
        const SizedBox(height: 16),
        ActionButton(
          'Về không gian học',
          onPressed: () => context.go('/learning'),
        ),
      ]);
    } else {
      final scope = PracticeScope(goal.id!, widget.planId, widget.taskId),
          provider = practiceControllerProvider(
            PracticeScope(goal.id!, widget.planId, widget.taskId),
          );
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
          const SizedBox(height: 14),
        ]);
      }
      if (view.error != null) {
        children.addAll([Notice(view.error!), const SizedBox(height: 12)]);
      }
      if (view.checkpoint.pending != null) {
        children.addAll([
          const Notice(
            'Yêu cầu đang chờ xác minh. Thử lại giữ nguyên key và nội dung; không tự sinh hoặc phát hành câu khác để thay thế.',
          ),
          const SizedBox(height: 12),
          ActionButton(
            view.checkpoint.attempts >= 3
                ? 'Đã đạt giới hạn 3 lần gửi'
                : 'Thử lại yêu cầu đang chờ',
            onPressed:
                view.loading ||
                    view.busy ||
                    view.needsSync ||
                    view.checkpoint.attempts >= 3
                ? null
                : controller.retry,
          ),
          const SizedBox(height: 16),
        ]);
      }
      if (b != null) {
        children.addAll([
          PaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  b.task.title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                MutedText(b.skillName),
                const SizedBox(height: 12),
                Text(b.task.content),
                const SizedBox(height: 12),
                Text('Tiêu chí: ${b.task.criteria}'),
                const SizedBox(height: 8),
                MutedText(taskStatus(b.task.status)),
                if (b.task.practiceCriteria != null) ...[
                  const SizedBox(height: 10),
                  MutedText(
                    'Cấu hình server: tối thiểu ${b.task.practiceCriteria!.minAnswers} lượt đủ tiêu chí · tỷ lệ đúng tối thiểu ${b.task.practiceCriteria!.minAccuracy.toStringAsFixed(2)}',
                  ),
                  if (b.task.practiceCriteria!.unassisted)
                    const MutedText(
                      'Lượt dùng gợi ý có thể không được tính là lượt luyện độc lập theo tiêu chí này.',
                    ),
                ],
                if (b.task.type == 'PRACTICE') ...[
                  const SizedBox(height: 12),
                  Text(
                    'Server ghi nhận: ${b.task.answered} lượt · ${b.task.qualifying} lượt đủ tiêu chí · ${b.task.correct} lượt đúng',
                  ),
                ],
                if (b.task.type == 'STUDY')
                  for (final source in b.task.sources) ...[
                    const SizedBox(height: 12),
                    Text('Nguồn: ${source.locator}'),
                  ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Notice(
            'Luyện tập giúp bạn củng cố kiến thức. Feedback và tiến độ học không phải kết quả đo năng lực và không thay đổi kết quả đánh giá năng lực.',
          ),
          const SizedBox(height: 16),
        ]);
        if (b.plan.status != 'ACTIVE' || !b.plan.usable) {
          children.addAll([
            const Notice(
              'Lộ trình này đã thay đổi hoặc không còn sử dụng được. Chỉ xem lịch sử; quay lại lộ trình để kiểm tra recovery.',
            ),
            const SizedBox(height: 12),
          ]);
        }
        if (!b.prerequisitesMet) {
          children.addAll([
            Notice(practiceMessage('task_prerequisite_incomplete')),
            const SizedBox(height: 12),
          ]);
        }
        if (b.task.type == 'REASSESS') {
          children.add(
            ActionButton(
              'Mở đánh giá lại',
              onPressed: () => context.push(
                Uri(
                  path: '/reassessment/${b.plan.id}/${b.task.id}',
                  queryParameters: {
                    'goal': b.plan.goalId,
                    'baseline': b.plan.assessmentId,
                  },
                ).toString(),
              ),
            ),
          );
        } else {
          if (b.task.type == 'PRACTICE') {
            children.addAll([
              if (b.prerequisitesMet ||
                  b.readiness.code != 'task_prerequisite_incomplete')
                Notice(practiceMessage(b.readiness.code)),
              const SizedBox(height: 16),
            ]);
            if (b.generation != null) {
              final job = b.generation!;
              children.addAll([
                const SectionTitle('Yêu cầu sinh câu luyện tập'),
                PaperCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(switch (job.status) {
                        'QUEUED' => 'Đang chờ sinh câu',
                        'RUNNING' => 'Đang sinh câu',
                        'SUCCEEDED' => 'Đã xử lý yêu cầu sinh câu',
                        'FALLBACK' => 'Đang dùng phương án thay thế',
                        'FAILED' => 'Chưa sinh được câu',
                        _ => 'Chưa có trạng thái',
                      }),
                      const SizedBox(height: 8),
                      Text(
                        job.ready
                            ? 'Có câu được server xác nhận đủ điều kiện luyện tập.'
                            : practiceMessage(job.reason),
                      ),
                      const SizedBox(height: 8),
                      const MutedText(
                        'Sinh xong không đồng nghĩa được phát hành. Câu AI cần kiểm duyệt và release; nhận câu từ ngân hàng không bảo đảm là câu vừa sinh.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ]);
            }
            children.addAll([
              const SectionTitle('Luyện tập có kiểm soát'),
              CupertinoSlidingSegmentedControl<PracticeDifficulty>(
                groupValue: difficulty,
                children: const {
                  PracticeDifficulty.introductory: Text('Cơ bản'),
                  PracticeDifficulty.standard: Text('Tiêu chuẩn'),
                  PracticeDifficulty.challenging: Text('Thử thách'),
                },
                onValueChanged: (value) {
                  if (!disabled && value != null) {
                    setState(() => difficulty = value);
                  }
                },
              ),
              const SizedBox(height: 12),
              ActionButton(
                'Yêu cầu sinh câu AI',
                onPressed:
                    disabled ||
                        !controller.allowed(
                          b,
                          PracticeCommand.generate,
                          difficulty.name.toUpperCase(),
                          ref.read(practiceClockProvider)(),
                        )
                    ? null
                    : () => controller.act(
                        PracticeCommand.generate,
                        argument: difficulty.name.toUpperCase(),
                      ),
              ),
              const SizedBox(height: 10),
              ActionButton(
                'Nhận câu luyện tập',
                secondary: true,
                onPressed:
                    disabled ||
                        !controller.allowed(
                          b,
                          PracticeCommand.issue,
                          null,
                          ref.read(practiceClockProvider)(),
                        )
                    ? null
                    : () => controller.act(PracticeCommand.issue),
              ),
              const SizedBox(height: 16),
              const MutedText(
                'Chỉ gửi khi bạn bấm. Server kiểm tra provider, quota, exposure và điều kiện phát hành.',
              ),
            ]);
          }
          final item = b.item;
          if (item != null) {
            final now = ref.read(practiceClockProvider)();
            children.addAll([
              const SectionTitle('Câu luyện tập đang xem'),
              if (!item.current)
                const Notice(
                  'Nguồn hoặc nội dung không còn đủ điều kiện hiện tại. Lời giải đã xem trước đó, nếu có, chỉ là lịch sử.',
                ),
              if (item.status == 'VOID')
                const Notice(
                  'Câu này đã bị vô hiệu hóa. Không ghi nhận một câu trả lời mới.',
                ),
              if (item.status == 'ISSUED' && item.expired(now))
                const Notice(
                  'Thời hạn trên thiết bị đã qua. Tải lại và kiểm tra với server trước khi tiếp tục; không tự cấp câu khác.',
                ),
              if (item.expiresAt != null)
                MutedText(
                  'Hạn câu: ${_date(item.expiresAt!)} · server kiểm tra thời hạn.',
                ),
              const SizedBox(height: 12),
              if (item.question != null)
                _PracticeQuestion(
                  key: ValueKey('${scope.key}:${item.id}'),
                  item: item,
                  disabled: disabled || !b.taskUsable || !item.canAnswer(now),
                  submit: (option) =>
                      controller.act(PracticeCommand.answer, argument: option),
                ),
              const SizedBox(height: 12),
              MutedText('Đã dùng ${item.hintCount} gợi ý cho câu này.'),
              if (view.hint != null && item.canAnswer(now)) ...[
                const SizedBox(height: 12),
                PaperCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(view.hint!.text),
                      const SizedBox(height: 10),
                      MutedText('Trích nguồn: ${view.hint!.source.locator}'),
                    ],
                  ),
                ),
              ] else if (item.hintCount > 0 && item.status == 'ISSUED')
                const MutedText(
                  'Nội dung gợi ý không lưu trên máy sau restart; không tự yêu cầu lại để tránh tính thêm lượt.',
                ),
              const SizedBox(height: 12),
              ActionButton(
                'Xem gợi ý từ nguồn',
                secondary: true,
                onPressed:
                    disabled ||
                        !controller.allowed(b, PracticeCommand.hint, null, now)
                    ? null
                    : () => controller.act(PracticeCommand.hint),
              ),
              if (item.feedback != null) ...[
                const SectionTitle('Feedback luyện tập'),
                PaperCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.feedback!.correct
                            ? 'Server ghi nhận: trả lời đúng'
                            : 'Server ghi nhận: trả lời chưa đúng',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Bạn chọn: ${_choice(item, item.feedback!.selected)}',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Đáp án được server xác nhận: ${_choice(item, item.feedback!.correctOption)}',
                      ),
                      const SizedBox(height: 12),
                      Text(item.feedback!.explanation),
                      const SizedBox(height: 12),
                      for (final source in item.feedback!.sources)
                        MutedText('Nguồn: ${source.locator}'),
                      const SizedBox(height: 12),
                      Text(
                        'Tiến độ server tại lượt trả lời: ${item.feedback!.answered} lượt · ${item.feedback!.qualifying} lượt đủ tiêu chí · ${item.feedback!.correctCount} lượt đúng',
                      ),
                      const SizedBox(height: 10),
                      const MutedText(
                        'Đây là feedback luyện tập, không phải kết luận đạt năng lực.',
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              ActionButton(
                'Báo cáo câu hỏi',
                secondary: true,
                onPressed: disabled ? null : () => _report(scope, item.id),
              ),
              if (view.checkpoint.reportItemId == item.id &&
                  view.checkpoint.reportId != null)
                const Notice('Server đã tiếp nhận báo cáo cho câu này.'),
            ]);
          }
          children.addAll([
            const SectionTitle('Hoàn thành nhiệm vụ'),
            ActionButton(
              b.task.type == 'STUDY'
                  ? 'Đánh dấu đã đọc tài liệu'
                  : 'Yêu cầu kiểm tra hoàn thành',
              onPressed:
                  disabled ||
                      !controller.allowed(
                        b,
                        PracticeCommand.complete,
                        null,
                        ref.read(practiceClockProvider)(),
                      )
                  ? null
                  : () => _complete(scope),
            ),
            const SizedBox(height: 10),
            const MutedText(
              'Server kiểm tra điều kiện và nhiệm vụ trước. Không coi việc đã đọc hoặc một câu đúng là đạt năng lực.',
            ),
          ]);
        }
        final history = b.history
            .where((row) => row.taskId == scope.taskId)
            .toList();
        children.addAll([
          const SectionTitle('Lịch sử của nhiệm vụ'),
          if (history.isEmpty)
            const MutedText('Chưa có lượt luyện tập trong trang lịch sử này.'),
          for (final row in history) ...[
            PaperCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(switch (row.status) {
                    'ISSUED' => 'Đã phát hành',
                    'ANSWERED' => 'Đã trả lời',
                    _ => 'Đã vô hiệu hóa',
                  }),
                  const SizedBox(height: 8),
                  MutedText(
                    'Phát hành: ${_date(row.issuedAt)} · ${row.hintCount} gợi ý',
                  ),
                  if (row.status == 'ANSWERED' && row.correct != null)
                    MutedText(
                      row.correct!
                          ? 'Lượt luyện tập: đúng'
                          : 'Lượt luyện tập: chưa đúng',
                    ),
                  const SizedBox(height: 8),
                  ActionButton(
                    'Xem lượt luyện tập',
                    key: ValueKey('practice-history-${row.id}'),
                    secondary: true,
                    onPressed: disabled
                        ? null
                        : () => controller.selectItem(row.id),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (view.more)
            ActionButton(
              'Tải thêm lịch sử',
              secondary: true,
              onPressed: disabled ? null : controller.moreHistory,
            ),
        ]);
      }
      children.addAll([
        const SizedBox(height: 20),
        ActionButton(
          'Tải lại nhiệm vụ',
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
      const SizedBox(height: 12),
      ActionButton(
        'Về lộ trình học',
        secondary: true,
        onPressed: () => context.go('/learning'),
      ),
    ]);
    return AppPage(
      title: 'Luyện tập để\nhiểu sâu hơn.',
      eyebrow: 'Nhiệm vụ học · Luyện tập',
      back: true,
      children: children,
    );
  }

  String _date(DateTime value) {
    final d = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  String _choice(PracticeItem item, String id) =>
      item.question?.choices.where((c) => c.id == id).firstOrNull?.text ?? id;
  Future<void> _complete(PracticeScope scope) async {
    final provider = practiceControllerProvider(scope),
        snapshot = ref.read(practiceControllerProvider(scope));
    final auth = ref.read(authSessionProvider),
        repo = ref.read(practiceRepositoryProvider),
        goal = ref.read(goalProvider);
    final accepted = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: const Text('Xác nhận hoàn thành nhiệm vụ?'),
        content: const Text(
          'Thao tác này ghi nhận việc học. Server vẫn kiểm tra tiêu chí; không cập nhật năng lực đánh giá.',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Để sau'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Gửi kiểm tra'),
          ),
        ],
      ),
    );
    if (!mounted ||
        accepted != true ||
        !identical(auth, ref.read(authSessionProvider)) ||
        !identical(repo, ref.read(practiceRepositoryProvider)) ||
        !identical(goal, ref.read(goalProvider)) ||
        !identical(snapshot, ref.read(provider))) {
      return;
    }
    await ref.read(provider.notifier).act(PracticeCommand.complete);
  }

  Future<void> _report(PracticeScope scope, String itemId) async {
    final snapshot = ref.read(practiceControllerProvider(scope)),
        auth = ref.read(authSessionProvider),
        repo = ref.read(practiceRepositoryProvider),
        goal = ref.read(goalProvider);
    final reason = await showCupertinoModalPopup<String>(
      context: context,
      builder: (dialog) => CupertinoActionSheet(
        title: const Text('Báo cáo vấn đề của câu hỏi'),
        actions: [
          for (final reason in practiceReports)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(dialog, reason),
              child: Text(reason),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Hủy'),
        ),
      ),
    );
    if (!mounted ||
        reason == null ||
        !identical(auth, ref.read(authSessionProvider)) ||
        !identical(repo, ref.read(practiceRepositoryProvider)) ||
        !identical(goal, ref.read(goalProvider)) ||
        !identical(snapshot, ref.read(practiceControllerProvider(scope))) ||
        snapshot.bundle?.item?.id != itemId) {
      return;
    }
    await ref
        .read(practiceControllerProvider(scope).notifier)
        .act(PracticeCommand.report, argument: reason);
  }
}

class _PracticeQuestion extends StatefulWidget {
  const _PracticeQuestion({
    super.key,
    required this.item,
    required this.disabled,
    required this.submit,
  });
  final PracticeItem item;
  final bool disabled;
  final void Function(String) submit;
  @override
  State<_PracticeQuestion> createState() => _PracticeQuestionState();
}

class _PracticeQuestionState extends State<_PracticeQuestion> {
  String? selected;
  @override
  Widget build(BuildContext context) {
    final question = widget.item.question!;
    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            question.stem,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
          ),
          if (question.code != null) ...[
            const SizedBox(height: 14),
            Text(question.code!),
          ],
          const SizedBox(height: 16),
          for (final choice in question.choices) ...[
            Semantics(
              selected: selected == choice.id,
              child: CupertinoButton(
                color: AppColors.resolve(
                  context,
                  selected == choice.id ? AppColors.tint : AppColors.surface,
                ),
                onPressed: widget.disabled
                    ? null
                    : () => setState(() => selected = choice.id),
                child: Row(
                  children: [
                    Icon(
                      selected == choice.id
                          ? CupertinoIcons.checkmark_circle_fill
                          : CupertinoIcons.circle,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        choice.text,
                        style: TextStyle(
                          color: AppColors.resolve(context, AppColors.ink),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          ActionButton(
            'Gửi đáp án luyện tập',
            onPressed: widget.disabled || selected == null
                ? null
                : () => widget.submit(selected!),
          ),
        ],
      ),
    );
  }
}
