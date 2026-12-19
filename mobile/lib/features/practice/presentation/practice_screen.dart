import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../auth/auth_providers.dart';
import '../../career/career.dart';
import '../../learning/presentation/learning_screen.dart'
    show taskStatus, taskTone;
import '../domain/practice.dart';
import '../practice_providers.dart';
import 'practice_controller.dart';

const _gap = SizedBox(height: AppSpacing.md);
const _gapLg = SizedBox(height: AppSpacing.lg);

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
  final _questionAnchor = GlobalKey(), _feedbackAnchor = GlobalKey();
  String? _focusedItem;
  void _focusItem(String identity, {required bool feedback}) {
    if (_focusedItem == identity) return;
    _focusedItem = identity;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _focusedItem != identity) return;
      final anchor =
          (feedback ? _feedbackAnchor : _questionAnchor).currentContext;
      if (anchor != null) {
        Scrollable.ensureVisible(
          anchor,
          alignment: .05,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
        );
      }
    });
  }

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
          tone: NoticeTone.error,
        ),
      );
    } else if (goal == null ||
        (widget.sourceGoal != null && widget.sourceGoal != goal.id)) {
      children.addAll([
        const Notice(
          'Nhiệm vụ thuộc mục tiêu khác hoặc bạn chưa chọn mục tiêu hiện tại.',
          tone: NoticeTone.warning,
        ),
        _gapLg,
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
          _gap,
        ]);
      }
      if (view.error != null) {
        children.addAll([Notice(view.error!, tone: NoticeTone.error), _gap]);
      }
      if (view.checkpoint.pending != null) {
        children.addAll([
          const Notice(
            'Yêu cầu đang chờ xác minh. Thử lại giữ nguyên key và nội dung; không tự sinh hoặc phát hành câu khác để thay thế.',
            tone: NoticeTone.warning,
          ),
          _gap,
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
          _gapLg,
        ]);
      }
      if (b != null) {
        final taskDetails = <Widget>[
          Text(b.task.content, style: AppTypography.body(context)),
          _gap,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tiêu chí: ${b.task.criteria}',
                style: AppTypography.bodyStrong(context).copyWith(fontSize: 14),
              ),
              if (b.task.practiceCriteria != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Để hoàn thành: tối thiểu ${b.task.practiceCriteria!.minAnswers} lượt đủ tiêu chí · tỷ lệ đúng tối thiểu ${b.task.practiceCriteria!.minAccuracy.toStringAsFixed(2)}',
                  style: AppTypography.tabular(AppTypography.caption(context)),
                ),
                if (b.task.practiceCriteria!.unassisted)
                  const MutedText(
                    'Lượt dùng gợi ý có thể không được tính là lượt luyện độc lập theo tiêu chí này.',
                  ),
              ],
              if (b.task.type == 'PRACTICE') ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Đã ghi nhận: ${b.task.answered} lượt · ${b.task.qualifying} lượt đủ tiêu chí · ${b.task.correct} lượt đúng',
                  style: AppTypography.tabular(
                    AppTypography.bodyStrong(context).copyWith(fontSize: 13.5),
                  ),
                ),
              ],
              if (b.task.type == 'STUDY')
                for (final source in b.task.sources) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        CupertinoIcons.book,
                        size: 15,
                        color: AppColors.resolve(context, AppColors.kickerInk),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Nguồn: ${source.locator}',
                          style: AppTypography.body(context)
                              .copyWith(fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                ],
            ],
          ),
        ];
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
                    StatusBadge(
                      taskStatus(b.task.status),
                      tone: taskTone(b.task.status),
                    ),
                    Text(
                      b.skillName,
                      style: AppTypography.caption(context).copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.resolve(context, AppColors.primary),
                      ),
                    ),
                  ],
                ),
                _gap,
                Text(b.task.title, style: heading(20, context: context)),
                const SizedBox(height: AppSpacing.sm),
                if (b.item == null)
                  ...taskDetails
                else
                  CupertinoExpansionTile(
                    title: Text(
                      'Mục tiêu & tiêu chí',
                      style: AppTypography.bodyStrong(context),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: taskDetails,
                    ),
                  ),
              ],
            ),
          ),
          _gapLg,
          const MutedText(
            'Luyện tập giúp bạn củng cố kiến thức. Feedback và tiến độ học không phải kết quả đo năng lực và không thay đổi kết quả đánh giá năng lực.',
          ),
          _gapLg,
        ]);
        if (b.plan.status != 'ACTIVE' || !b.plan.usable) {
          children.addAll([
            const Notice(
              'Lộ trình này đã thay đổi hoặc không còn sử dụng được. Chỉ xem lịch sử; quay lại lộ trình để kiểm tra recovery.',
              tone: NoticeTone.warning,
            ),
            _gap,
          ]);
        }
        if (!b.prerequisitesMet) {
          children.addAll([
            Notice(
              practiceMessage('task_prerequisite_incomplete'),
              tone: NoticeTone.warning,
            ),
            _gap,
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
          final item = b.item;
          if (item != null) {
            if (!disabled &&
                item.current &&
                b.plan.status == 'ACTIVE' &&
                b.plan.usable &&
                b.prerequisitesMet &&
                (b.taskUsable || item.feedback != null)) {
              _focusItem(
                '${scope.key}:${item.id}:${item.status}',
                feedback: item.feedback != null,
              );
            }
            final now = ref.read(practiceClockProvider)();
            children.addAll([
              const SectionTitle('Câu luyện tập đang xem'),
              if (!item.current) ...[
                const Notice(
                  'Nguồn hoặc nội dung không còn đủ điều kiện hiện tại. Lời giải đã xem trước đó, nếu có, chỉ là lịch sử.',
                  tone: NoticeTone.warning,
                ),
                _gap,
              ],
              if (item.status == 'VOID') ...[
                const Notice(
                  'Câu này đã bị vô hiệu hóa. Không ghi nhận một câu trả lời mới.',
                  tone: NoticeTone.warning,
                ),
                _gap,
              ],
              if (item.status == 'ISSUED' && item.expired(now)) ...[
                const Notice(
                  'Thời hạn trên thiết bị đã qua. Tải lại và kiểm tra với server trước khi tiếp tục; không tự cấp câu khác.',
                  tone: NoticeTone.warning,
                ),
                _gap,
              ],
              if (item.expiresAt != null) ...[
                Text(
                  'Hạn câu: ${_date(item.expiresAt!)} · server kiểm tra thời hạn.',
                  style: AppTypography.tabular(AppTypography.caption(context)),
                ),
                _gap,
              ],
              if (item.question != null)
                KeyedSubtree(
                  key: _questionAnchor,
                  child: _PracticeQuestion(
                    key: ValueKey('${scope.key}:${item.id}'),
                    item: item,
                    disabled: disabled || !b.taskUsable || !item.canAnswer(now),
                    submit: (option) => controller.act(
                      PracticeCommand.answer,
                      argument: option,
                    ),
                  ),
                ),
              if (item.feedback != null) ...[
                KeyedSubtree(
                  key: _feedbackAnchor,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionTitle('Kết quả luyện tập'),
                      _FeedbackCard(item: item, choice: _choice),
                    ],
                  ),
                ),
                _gap,
                MutedText('Đã dùng ${item.hintCount} gợi ý cho câu này.'),
              ],
              _gapLg,
              if (item.feedback == null)
                PaperCard(
                  color: AppColors.paper,
                  padding: AppSpacing.lg,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            CupertinoIcons.lightbulb,
                            size: 18,
                            color: AppColors.resolve(
                              context,
                              AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Đã dùng ${item.hintCount} gợi ý cho câu này.',
                              style: AppTypography.tabular(
                                AppTypography.bodyStrong(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (view.hint != null && item.canAnswer(now)) ...[
                        _gap,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              view.hint!.text,
                              style: AppTypography.body(context),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            MutedText(
                              'Trích nguồn: ${view.hint!.source.locator}',
                            ),
                          ],
                        ),
                      ] else if (item.hintCount > 0 &&
                          item.status == 'ISSUED') ...[
                        _gap,
                        const MutedText(
                          'Nội dung gợi ý không lưu trên máy sau restart; không tự yêu cầu lại để tránh tính thêm lượt.',
                        ),
                      ],
                      _gap,
                      ActionButton(
                        'Xem gợi ý từ nguồn',
                        secondary: true,
                        onPressed:
                            disabled ||
                                !controller.allowed(
                                  b,
                                  PracticeCommand.hint,
                                  null,
                                  now,
                                )
                            ? null
                            : () => controller.act(PracticeCommand.hint),
                      ),
                    ],
                  ),
                ),

              _gapLg,
              ActionButton(
                'Báo cáo câu hỏi',
                secondary: true,
                onPressed: disabled ? null : () => _report(scope, item.id),
              ),
              if (view.checkpoint.reportItemId == item.id &&
                  view.checkpoint.reportId != null) ...[
                _gap,
                const Notice(
                  'Server đã tiếp nhận báo cáo cho câu này.',
                  tone: NoticeTone.success,
                ),
              ],
            ]);
          }
          if (b.task.type == 'PRACTICE' && b.task.status == 'COMPLETED') {
            children.addAll([
              _gap,
              const Notice(
                'Nhiệm vụ đã hoàn thành. Bạn vẫn có thể xem lịch sử.',
                tone: NoticeTone.success,
              ),
            ]);
          }
          if (b.task.type == 'PRACTICE' && b.task.status != 'COMPLETED') {
            children.addAll([
              if (b.prerequisitesMet ||
                  b.readiness.code != 'task_prerequisite_incomplete')
                Notice(
                  practiceMessage(b.readiness.code),
                  tone: b.readiness.ready
                      ? NoticeTone.info
                      : NoticeTone.warning,
                ),
              _gapLg,
            ]);
            if (b.generation != null) {
              final job = b.generation!;
              children.addAll([
                const SectionTitle('Yêu cầu sinh câu luyện tập'),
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
                          StatusBadge(
                            switch (job.status) {
                              'QUEUED' => 'Đang chờ sinh câu',
                              'RUNNING' => 'Đang sinh câu',
                              'SUCCEEDED' => 'Đã xử lý yêu cầu sinh câu',
                              'FALLBACK' => 'Đang dùng phương án thay thế',
                              'FAILED' => 'Chưa sinh được câu',
                              _ => 'Chưa có trạng thái',
                            },
                            tone: switch (job.status) {
                              'QUEUED' => StatusTone.info,
                              'RUNNING' => StatusTone.accent,
                              'SUCCEEDED' => StatusTone.success,
                              'FALLBACK' => StatusTone.warning,
                              'FAILED' => StatusTone.error,
                              _ => StatusTone.neutral,
                            },
                          ),
                        ],
                      ),
                      _gap,
                      Text(
                        job.ready
                            ? 'Có câu được server xác nhận đủ điều kiện luyện tập.'
                            : practiceMessage(job.reason),
                        style: AppTypography.body(context),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      const MutedText(
                        'Sinh xong không đồng nghĩa được phát hành. Câu AI cần kiểm duyệt và release; nhận câu từ ngân hàng không bảo đảm là câu vừa sinh.',
                      ),
                    ],
                  ),
                ),
                _gapLg,
              ]);
            }
            children.addAll([
              const SectionTitle('Luyện tập có kiểm soát'),
              PaperCard(
                padding: AppSpacing.lg,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CupertinoSlidingSegmentedControl<PracticeDifficulty>(
                      groupValue: difficulty,
                      backgroundColor: AppColors.resolve(
                        context,
                        AppColors.tint,
                      ),
                      thumbColor: AppColors.resolve(context, AppColors.surface),
                      children: {
                        for (final (level, label) in [
                          (PracticeDifficulty.introductory, 'Cơ bản'),
                          (PracticeDifficulty.standard, 'Tiêu chuẩn'),
                          (PracticeDifficulty.challenging, 'Thử thách'),
                        ])
                          level: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.xs,
                            ),
                            child: Text(
                              label,
                              style: AppTypography.bodyStrong(context)
                                  .copyWith(fontSize: 13),
                            ),
                          ),
                      },
                      onValueChanged: (value) {
                        if (!disabled && value != null) {
                          setState(() => difficulty = value);
                        }
                      },
                    ),
                    _gapLg,
                    ActionButton(
                      'Yêu cầu sinh câu AI',
                      secondary: true,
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
                    _gap,
                    ActionButton(
                      'Nhận câu luyện tập',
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
                    _gap,
                    const MutedText(
                      'Chỉ gửi khi bạn bấm. Câu hỏi mới cần được kiểm tra trước khi luyện tập.',
                    ),
                  ],
                ),
              ),
            ]);
          }
          if (b.task.status != 'COMPLETED') {
            children.addAll([
              const SectionTitle('Hoàn thành nhiệm vụ'),
              PaperCard(
                color: AppColors.paper,
                padding: AppSpacing.lg,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
                    _gap,
                    const MutedText(
                      'Điều kiện hoàn thành được kiểm tra theo tiêu chí và nhiệm vụ trước. Đọc tài liệu hay trả lời đúng một câu chưa có nghĩa là đạt năng lực.',
                    ),
                  ],
                ),
              ),
            ]);
          }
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
              padding: AppSpacing.lg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusBadge(
                        switch (row.status) {
                          'ISSUED' => 'Đã phát hành',
                          'ANSWERED' => 'Đã trả lời',
                          _ => 'Đã vô hiệu hóa',
                        },
                        tone: switch (row.status) {
                          'ISSUED' => StatusTone.info,
                          'ANSWERED' => StatusTone.accent,
                          _ => StatusTone.neutral,
                        },
                      ),
                      if (row.status == 'ANSWERED' && row.correct != null)
                        Text(
                          row.correct!
                              ? 'Lượt luyện tập: đúng'
                              : 'Lượt luyện tập: chưa đúng',
                          style: AppTypography.caption(context),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Phát hành: ${_date(row.issuedAt)} · ${row.hintCount} gợi ý',
                    style: AppTypography.tabular(
                      AppTypography.caption(context),
                    ),
                  ),
                  _gap,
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
            _gap,
          ],
          if (view.more)
            ActionButton(
              'Tải thêm lịch sử',
              secondary: true,
              onPressed: disabled ? null : controller.moreHistory,
            ),
        ]);
      }
      if (view.error != null || view.needsSync || sync.hasError) {
        children.addAll([
          const Hairline(space: AppSpacing.xl),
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
    }
    children.addAll([
      _gap,
      ActionButton(
        'Về lộ trình học',
        secondary: true,
        onPressed: () => context.go('/learning'),
      ),
    ]);
    return AppPage(
      title: 'Luyện tập',
      compact: true,
      onRefresh: () async {
        if (goal?.id == null || sync.isLoading) return;
        final provider = practiceControllerProvider(
          PracticeScope(goal!.id!, widget.planId, widget.taskId),
        );
        final current = ref.read(provider);
        if (current.loading || current.busy) return;
        final controller = ref.read(provider.notifier);
        ref.invalidate(goalRefreshProvider);
        await controller.refresh();
      },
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

class _FeedbackCard extends StatelessWidget {
  const _FeedbackCard({required this.item, required this.choice});
  final PracticeItem item;
  final String Function(PracticeItem, String) choice;
  @override
  Widget build(BuildContext context) {
    final f = item.feedback!;
    final color = f.correct ? AppColors.success : AppColors.warning;
    return PaperCard(
      borderColor: f.correct
          ? AppColors.successBorder
          : AppColors.warningBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                f.correct
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.exclamationmark_circle_fill,
                size: 22,
                color: AppColors.resolve(context, color),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  f.correct
                      ? 'Đã ghi nhận: trả lời đúng'
                      : 'Đã ghi nhận: trả lời chưa đúng',
                  style: AppTypography.cardTitle(context)
                      .copyWith(color: AppColors.resolve(context, color)),
                ),
              ),
            ],
          ),
          _gap,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Bạn chọn: ${choice(item, f.selected)}',
                style: AppTypography.body(context),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Đáp án: ${choice(item, f.correctOption)}',
                style: AppTypography.bodyStrong(context),
              ),
            ],
          ),
          _gap,
          Text(f.explanation, style: AppTypography.body(context)),
          if (f.sources.isNotEmpty) ...[
            _gap,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final source in f.sources)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        CupertinoIcons.book,
                        size: 15,
                        color: AppColors.resolve(context, AppColors.kickerInk),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: MutedText('Nguồn: ${source.locator}')),
                    ],
                  ),
              ],
            ),
          ],
          _gap,
          Text(
            'Tiến độ sau lượt trả lời: ${f.answered} lượt · ${f.qualifying} lượt đủ tiêu chí · ${f.correctCount} lượt đúng',
            style: AppTypography.tabular(AppTypography.caption(context)),
          ),
          const SizedBox(height: AppSpacing.sm),
          const MutedText(
            'Đây là feedback luyện tập, không phải kết luận đạt năng lực.',
          ),
        ],
      ),
    );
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
      padding: AppSpacing.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            question.stem,
            style: heading(19, context: context).copyWith(height: 1.4),
          ),
          if (question.code != null) ...[_gapLg, CodePanel(question.code!)],
          const SizedBox(height: AppSpacing.xl),
          for (final (i, choice) in question.choices.indexed)
            ChoiceCard(
              leadingLabel: i < 26 ? '${String.fromCharCode(65 + i)}.' : null,
              label: choice.text,
              selected: selected == choice.id,
              onTap: widget.disabled
                  ? null
                  : () => setState(() => selected = choice.id),
            ),
          const SizedBox(height: AppSpacing.sm),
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
