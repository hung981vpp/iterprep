import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../../competency/competency_providers.dart';
import '../../auth/auth_providers.dart';
import '../assessment.dart';
import '../domain/assessment_session.dart';
import 'session_controller.dart';
import 'session_gateway.dart';

const _gap = SizedBox(height: AppSpacing.md);
const _gapLg = SizedBox(height: AppSpacing.lg);

/// Compact goal context shared by the learner screens.
class GoalContextCard extends StatelessWidget {
  const GoalContextCard({
    super.key,
    required this.kicker,
    required this.goal,
    this.extra = const [],
  });
  final String kicker;
  final CareerGoal goal;
  final List<Widget> extra;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: kicker,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(goal.role, style: AppTypography.cardTitle(context)),
        const SizedBox(height: AppSpacing.xs),
        MutedText('${goal.level} · ${goal.technology}'),
        ...extra,
      ],
    ),
  );
}

/// Session state and progress. Counts come from the server session.
class SessionHeader extends StatelessWidget {
  const SessionHeader({
    super.key,
    required this.openLabel,
    required this.paused,
    required this.answered,
  });
  final String openLabel;
  final bool paused;
  final int answered;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.md,
    runSpacing: AppSpacing.sm,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      StatusBadge(
        paused ? 'Đang tạm dừng' : openLabel,
        tone: paused ? StatusTone.warning : StatusTone.accent,
      ),
      Text(
        'Đã trả lời $answered câu',
        style: AppTypography.tabular(AppTypography.bodyStrong(context)),
      ),
    ],
  );
}

class AssessmentScreen extends ConsumerWidget {
  const AssessmentScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(goalProvider);
    final view = ref.watch(assessmentSessionProvider);
    final readiness = ref.watch(readinessProvider);
    final controller = ref.read(assessmentSessionProvider.notifier);
    final session = view.session;
    if (session != null && view.identity?.mode == 'REASSESS') {
      return SessionGateway(key: ValueKey(session.id), session: session);
    }
    if (session != null && view.identity == null) {
      return AppPage(
        title: 'Đang xác minh loại phiên.',
        compact: true,
        children: [
          const Notice(
            'Tải lại để xác minh phiên trước khi tiếp tục.',
            tone: NoticeTone.warning,
          ),
          _gapLg,
          ActionButton(
            'Tải lại trạng thái',
            onPressed: view.loading || view.busy ? null : controller.refresh,
          ),
        ],
      );
    }

    final names =
        goal?.frameworkId != null &&
            (session == null || session.goalId == goal!.id)
        ? ref
                  .watch(assessmentSkillNamesProvider(goal!.frameworkId!))
                  .asData
                  ?.value ??
              const <String, String>{}
        : const <String, String>{};
    final disabled =
        view.busy || view.loading || view.retryPending || view.needsSync;
    final paused = session?.status == 'PAUSED';
    return AppPage(
      title: 'Đánh giá',
      compact: true,
      subtitle: 'Chọn phương án phù hợp nhất.',
      children: [
        if (goal != null) ...[
          GoalContextCard(kicker: 'Mục tiêu đánh giá', goal: goal),
          _gapLg,
        ],
        if (view.loading || view.busy) ...[
          const Center(child: CupertinoActivityIndicator()),
          _gapLg,
        ],
        if (view.error != null) ...[
          Notice(view.error!, tone: NoticeTone.error),
          _gap,
        ],
        if (view.retryPending) ...[
          const Notice(
            'Chưa xác nhận được thao tác vừa gửi. Thử lại giữ nguyên yêu cầu để tránh ghi nhận hai lần.',
            tone: NoticeTone.warning,
          ),
          _gap,
          ActionButton(
            'Thử lại yêu cầu',
            onPressed: view.busy || view.loading ? null : controller.retry,
          ),
          _gap,
        ],
        if (session != null) ...[
          if (session.measurementMode == 'EXPLORATORY') ...[
            const Notice(
              'Đánh giá thăm dò · chưa hiệu chuẩn. Bài làm ghi nhận phản hồi theo kỹ năng, không tính điểm năng lực chính thức.',
            ),
            _gap,
          ],
          if (goal != null && session.goalId != goal.id) ...[
            const Notice(
              'Phiên này thuộc mục tiêu trước. Hãy hoàn tất hoặc hủy phiên trước khi bắt đầu mục tiêu mới.',
              tone: NoticeTone.warning,
            ),
            _gapLg,
          ],
          if (!session.terminal) ...[
            SessionHeader(
              openLabel: 'Phiên đang mở',
              paused: paused,
              answered: session.answeredCount,
            ),
            _gapLg,
            if (paused) ...[
              const Notice(
                'Phiên đang tạm dừng. Thời hạn của phiên vẫn giữ nguyên.',
                tone: NoticeTone.warning,
              ),
              _gapLg,
              ActionButton(
                'Tiếp tục đánh giá',
                onPressed: disabled
                    ? null
                    : () => controller.transition('resume'),
              ),
            ] else if (session.question != null)
              AssessmentQuestionCard(
                key: ValueKey('${session.id}:${session.question!.itemId}'),
                question: session.question!,
                disabled: disabled,
                submit: (id) => controller.answer(id),
              )
            else ...[
              const Notice('Chưa có câu hỏi đang phát hành.'),
              _gapLg,
              ActionButton(
                'Nhận câu tiếp theo',
                onPressed: disabled
                    ? null
                    : () => controller.transition('next'),
              ),
            ],
            const Hairline(space: AppSpacing.xl),
            const Kicker('Điều khiển phiên'),
            _gap,
            if (!paused && session.question != null) ...[
              ActionButton(
                'Tạm dừng',
                secondary: true,
                onPressed: disabled
                    ? null
                    : () => controller.transition('pause'),
              ),
              _gap,
            ],
            if (!paused && session.question == null) ...[
              ActionButton(
                'Kết thúc khi đủ điều kiện',
                secondary: true,
                onPressed: disabled
                    ? null
                    : () => _confirm(context, ref, 'finish'),
              ),
              _gap,
            ],
            ActionButton(
              'Hủy phiên',
              secondary: true,
              onPressed: disabled
                  ? null
                  : () => _confirm(context, ref, 'cancel'),
            ),
          ] else ...[
            AssessmentResultsCard(session: session, names: names),
            _gapLg,
            if (session.status == 'COMPLETED' &&
                session.measurementMode == 'CALIBRATED') ...[
              ActionButton(
                'Xem hồ sơ năng lực',
                onPressed: () {
                  ref.invalidate(competencyProfileProvider);
                  context.push(
                    Uri(
                      path: '/competency',
                      queryParameters: {
                        'goal': session.goalId,
                        'assessment': session.id,
                      },
                    ).toString(),
                  );
                },
              ),
              _gap,
            ],
            ActionButton(
              'Về phiên hiện tại',
              secondary: true,
              onPressed: disabled ? null : controller.returnToCurrent,
            ),
          ],
        ] else if (goal == null) ...[
          const Notice(
            'Chọn mục tiêu nghề nghiệp để xác định phạm vi đánh giá.',
          ),
          const SizedBox(height: AppSpacing.xxl),
          ActionButton('Chọn mục tiêu', onPressed: () => context.push('/goal')),
        ] else ...[
          readiness.when(
            loading: () => const Center(child: CupertinoActivityIndicator()),
            error: (e, s) => const Notice(
              'Chưa kiểm tra được điều kiện đánh giá. Vui lòng tải lại.',
              tone: NoticeTone.error,
            ),
            data: (v) => Notice(
              v?.reason ?? 'Chưa có thông tin điều kiện đánh giá.',
              tone: v?.ready == true ? NoticeTone.info : NoticeTone.warning,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          ActionButton(
            readiness.asData?.value?.ready == true
                ? 'Bắt đầu đánh giá'
                : 'Đánh giá chưa mở',
            onPressed:
                disabled ||
                    view.error != null ||
                    goal.id == null ||
                    readiness.asData?.value?.ready != true
                ? null
                : () => controller.start(goal.id!),
          ),
        ],
        const Hairline(space: AppSpacing.xl),
        ActionButton(
          'Lịch sử đánh giá',
          secondary: true,
          onPressed: () => context.push('/history'),
        ),
        _gap,
        ActionButton(
          'Tải lại trạng thái',
          secondary: true,
          onPressed: view.busy || view.loading
              ? null
              : () {
                  ref.invalidate(readinessProvider);
                  controller.refresh();
                },
        ),
      ],
    );
  }

  Future<void> _confirm(
    BuildContext context,
    WidgetRef ref,
    String action,
  ) async {
    final snapshot = ref.read(assessmentSessionProvider);
    final repo = ref.read(assessmentRepositoryProvider);
    final auth = ref.read(authSessionProvider);
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(
          action == 'cancel' ? 'Hủy phiên đánh giá?' : 'Kết thúc phiên?',
        ),
        content: Text(
          action == 'cancel'
              ? 'Phiên đã hủy không thể tiếp tục. Không công bố kết quả từ phiên bị hủy.'
              : 'Máy chủ chỉ kết thúc nếu đáp ứng chính sách dừng. Hoàn tất phiên chưa đồng nghĩa đủ bằng chứng năng lực.',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Để sau'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: action == 'cancel',
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (!context.mounted ||
        confirmed != true ||
        !identical(auth, ref.read(authSessionProvider)) ||
        !identical(repo, ref.read(assessmentRepositoryProvider)) ||
        !identical(snapshot, ref.read(assessmentSessionProvider))) {
      return;
    }
    await ref.read(assessmentSessionProvider.notifier).transition(action);
  }
}

class AssessmentQuestionCard extends StatefulWidget {
  const AssessmentQuestionCard({
    super.key,
    required this.question,
    required this.disabled,
    required this.submit,
  });
  final AssessmentQuestion question;
  final bool disabled;
  final void Function(String) submit;
  @override
  State<AssessmentQuestionCard> createState() => _AssessmentQuestionCardState();
}

class _AssessmentQuestionCardState extends State<AssessmentQuestionCard> {
  String? selected;
  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    final due = q.expiresAt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return PaperCard(
      padding: AppSpacing.xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text('Câu ${q.number}', style: AppTypography.kicker(context)),
              Text(
                'Hạn trả lời: ${two(due.hour)}:${two(due.minute)} · Máy chủ kiểm tra thời hạn.',
                style: AppTypography.tabular(AppTypography.caption(context)),
              ),
            ],
          ),
          _gap,
          Text(
            q.stem,
            style: heading(20, context: context).copyWith(height: 1.4),
          ),
          if (q.codeSnippet != null) ...[_gapLg, CodePanel(q.codeSnippet!)],
          const SizedBox(height: AppSpacing.xl),
          for (var i = 0; i < q.options.length; i++)
            ChoiceCard(
              key: ValueKey('assessment-choice-${q.options[i].id}'),
              leadingLabel: i < 26 ? '${String.fromCharCode(65 + i)}.' : null,
              label: q.options[i].text,
              selected: selected == q.options[i].id,
              onTap: widget.disabled
                  ? null
                  : () => setState(() => selected = q.options[i].id),
            ),
          const SizedBox(height: AppSpacing.sm),
          ActionButton(
            'Gửi câu trả lời',
            onPressed: widget.disabled || selected == null
                ? null
                : () => widget.submit(selected!),
          ),
          _gap,
          const MutedText(
            'Đáp án và lời giải không hiển thị trong phiên đánh giá.',
          ),
        ],
      ),
    );
  }
}

class AssessmentResultsCard extends StatelessWidget {
  const AssessmentResultsCard({
    super.key,
    required this.session,
    required this.names,
  });
  final Map<String, String> names;
  final AssessmentSession session;
  @override
  Widget build(BuildContext context) {
    final cancelled = session.status == 'CANCELLED';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaperCard(
          color: AppColors.paper,
          padding: AppSpacing.lg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: StatusBadge(
                  cancelled ? 'Không tính kết quả' : 'Phiên kết thúc',
                  tone: cancelled ? StatusTone.warning : StatusTone.info,
                ),
              ),
              _gap,
              Text(
                cancelled ? 'Phiên đã hủy' : 'Đã hoàn tất phiên',
                style: heading(22, context: context),
              ),
              const SizedBox(height: AppSpacing.xs),
              MutedText('Đã ghi nhận ${session.answeredCount} câu trả lời.'),
            ],
          ),
        ),
        _gapLg,
        if (session.measurementMode == 'EXPLORATORY' && !cancelled) ...[
          const Notice(
            'Đây là kết quả của bài thăm dò, không phải mức năng lực hay kết luận đạt/chưa đạt.',
          ),
          _gap,
          for (final observation in session.exploratorySummary)
            PaperCard(
              padding: AppSpacing.lg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    names[observation.skillId] ?? 'Kỹ năng',
                    style: AppTypography.cardTitle(context),
                  ),
                  _gap,
                  Text(
                    '${observation.correct}/${observation.answered} câu đúng trong bài thăm dò',
                  ),
                ],
              ),
            ),
        ] else if (!session.resultAvailable ||
            session.status != 'COMPLETED' ||
            session.measurementMode != 'CALIBRATED')
          const Notice(
            'Chưa đủ điều kiện công bố kết quả năng lực. Không suy ra đạt hoặc chưa đạt từ số câu đã trả lời.',
            tone: NoticeTone.warning,
          )
        else ...[
          if (session.measurementMode == 'EXPLORATORY')
            const Notice(
              'Kết quả thăm dò; không coi là kết luận năng lực chính thức.',
              tone: NoticeTone.warning,
            ),
          for (final r in session.results) ...[
            PaperCard(
              padding: AppSpacing.lg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    names[r.skillId] ??
                        'Kỹ năng ${session.results.indexOf(r) + 1}',
                    style: AppTypography.cardTitle(context),
                  ),
                  _gap,
                  StatusBadge(
                    switch (r.status) {
                      'MET' => 'Đạt mục tiêu',
                      'BELOW' => 'Chưa đạt mục tiêu',
                      _ => 'Chưa đủ bằng chứng',
                    },
                    tone: switch (r.status) {
                      'MET' => StatusTone.success,
                      'BELOW' => StatusTone.warning,
                      _ => StatusTone.neutral,
                    },
                  ),
                  _gap,
                  Text(
                    '${r.evidenceCount} lượt trả lời',
                    style: AppTypography.tabular(
                      AppTypography.caption(context),
                    ),
                  ),
                  if (r.theta != null && r.sd != null)
                    Text(
                      'Ước lượng: ${r.theta!.toStringAsFixed(2)} · Độ bất định SD: ${r.sd!.toStringAsFixed(2)}',
                      style: AppTypography.tabular(
                        AppTypography.caption(context),
                      ),
                    ),
                ],
              ),
            ),
            _gap,
          ],
        ],
      ],
    );
  }
}
