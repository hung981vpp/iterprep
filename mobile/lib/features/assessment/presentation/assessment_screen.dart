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
import 'assessment_intro_card.dart';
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
    Future<void> refresh() async {
      final current = ref.read(assessmentSessionProvider);
      if (current.busy ||
          current.loading ||
          ref.read(readinessProvider).isLoading) {
        return;
      }
      await Future.wait<void>([
        ref.read(assessmentSessionProvider.notifier).refresh(),
        // The provider exposes failures in the page; always finish the gesture.
        ref
            .refresh(readinessProvider.future)
            .then<void>((_) {}, onError: (Object error, StackTrace stack) {}),
      ]);
    }

    final navigationBar = AppNavigationBar(
      title: 'Đánh giá',
      textScaler: MediaQuery.textScalerOf(context),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _AssessmentUtilityButton(
            label: 'Lịch sử đánh giá',
            icon: CupertinoIcons.clock,
            onPressed: () => context.push('/history'),
          ),
          const SizedBox(width: AppSpacing.sm),
          _AssessmentUtilityButton(
            label: 'Tải lại trạng thái',
            icon: CupertinoIcons.refresh,
            onPressed: view.busy || view.loading || readiness.isLoading
                ? null
                : refresh,
          ),
        ],
      ),
    );
    if (session != null && view.identity?.mode == 'REASSESS') {
      return SessionGateway(key: ValueKey(session.id), session: session);
    }
    if (session != null && view.identity == null) {
      return AppPage(
        title: 'Đang xác minh loại phiên.',
        compact: true,
        navigationBar: navigationBar,
        onRefresh: refresh,
        children: [
          const Notice(
            'Tải lại để xác minh phiên trước khi tiếp tục.',
            tone: NoticeTone.warning,
          ),
          _gapLg,
          ActionButton(
            'Tải lại trạng thái',
            onPressed: view.loading || view.busy || readiness.isLoading
                ? null
                : refresh,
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
      loading:
          session == null && (view.loading || view.busy || readiness.isLoading),
      navigationBar: navigationBar,
      onRefresh: refresh,
      children: [
        if (goal != null && session != null) ...[
          GoalContextCard(kicker: 'Mục tiêu đánh giá', goal: goal),
          _gapLg,
        ],
        if (session != null && (view.loading || view.busy)) ...[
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
          if (session.measurementMode == 'EXPLORATORY' &&
              !session.terminal) ...[
            const Notice(
              'Bài thăm dò ghi nhận phản hồi theo kỹ năng, chưa kết luận mức năng lực.',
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
              openLabel: 'Đang làm bài',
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
            const Kicker('Tùy chọn bài làm'),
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
                session.goalId == goal?.id &&
                session.resultAvailable &&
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
            if (session.status == 'COMPLETED' &&
                session.goalId == goal?.id) ...[
              PaperCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Kicker('Bước tiếp theo'),
                    _gap,
                    Text(
                      'Tiếp tục với ôn tập',
                      style: AppTypography.cardTitle(context),
                    ),
                    _gap,
                    MutedText(
                      session.measurementMode == 'EXPLORATORY'
                          ? 'Bài thăm dò chưa dùng để tạo lộ trình cá nhân hóa. Xem bước ôn tập phù hợp với dữ liệu hiện có.'
                          : 'Xem điều kiện và lộ trình cho mục tiêu này. Bạn sẽ xem và xác nhận trước khi bắt đầu học.',
                    ),
                    _gapLg,
                    ActionButton(
                      'Xem bước ôn tập',
                      onPressed: disabled
                          ? null
                          : () => context.push(
                              Uri(
                                path: '/learning',
                                queryParameters: {
                                  'goal': session.goalId,
                                  if (session.resultAvailable &&
                                      session.measurementMode == 'CALIBRATED')
                                    'assessment': session.id,
                                },
                              ).toString(),
                            ),
                    ),
                  ],
                ),
              ),
              _gapLg,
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
        ] else if (!view.loading) ...[
          AssessmentIntroCard(
            goal: goal,
            readiness: readiness.asData?.value,
            loading: readiness.isLoading,
            failed: readiness.hasError,
            onStart:
                disabled ||
                    view.error != null ||
                    readiness.isLoading ||
                    readiness.hasError ||
                    goal.id == null ||
                    readiness.asData?.value?.ready != true
                ? null
                : () => controller.start(goal.id!),
          ),
        ],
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

class _AssessmentUtilityButton extends StatelessWidget {
  const _AssessmentUtilityButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    enabled: onPressed != null,
    child: CupertinoButton(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.all(6),
      onPressed: onPressed,
      child: ExcludeSemantics(
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.resolve(context, AppColors.paper),
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: 20,
            color: AppColors.resolve(
              context,
              onPressed == null ? AppColors.disabledInk : AppColors.kickerInk,
            ),
          ),
        ),
      ),
    ),
  );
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
                'Trả lời trước ${two(due.hour)}:${two(due.minute)}',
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
    final exploratory = session.measurementMode == 'EXPLORATORY';
    final published =
        session.status == 'COMPLETED' &&
        session.resultAvailable &&
        session.measurementMode == 'CALIBRATED';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaperCard(
          padding: AppSpacing.xl,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.resolve(context, AppColors.paper),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  cancelled ? CupertinoIcons.doc : CupertinoIcons.doc_checkmark,
                  color: AppColors.resolve(context, AppColors.kickerInk),
                  size: 26,
                ),
              ),
              _gapLg,
              Align(
                alignment: Alignment.centerLeft,
                child: StatusBadge(
                  cancelled
                      ? 'Không tính kết quả'
                      : exploratory
                      ? 'Kết quả thăm dò'
                      : published
                      ? 'Kết quả đã công bố'
                      : 'Chưa có kết luận năng lực',
                  tone: cancelled ? StatusTone.neutral : StatusTone.accent,
                ),
              ),
              _gap,
              Text(
                cancelled ? 'Phiên đã hủy' : 'Đã hoàn tất phiên',
                style: heading(22, context: context),
              ),
              const SizedBox(height: AppSpacing.xs),
              MutedText('Đã ghi nhận ${session.answeredCount} câu trả lời.'),
              _gap,
              MutedText(
                cancelled
                    ? 'Bài làm đã dừng và không có kết quả năng lực từ phiên này.'
                    : exploratory
                    ? 'Cảm ơn bạn đã tham gia. Xem phản hồi của bài làm bên dưới.'
                    : published
                    ? 'Xem từng kỹ năng để hiểu kết quả so với mục tiêu của bạn.'
                    : 'Bài làm đã được lưu. Cần thêm dữ liệu phù hợp trước khi kết luận mức năng lực.',
              ),
            ],
          ),
        ),
        _gapLg,
        if (exploratory && !cancelled) ...[
          const Notice(
            'Đây là kết quả của bài thăm dò, không phải mức năng lực hay kết luận đạt/chưa đạt.',
          ),
          const SectionTitle('Phản hồi theo kỹ năng'),
          if (session.exploratorySummary.isEmpty)
            const MutedText('Chưa có phản hồi theo kỹ năng cho bài làm này.'),
          for (final observation in session.exploratorySummary.indexed) ...[
            PaperCard(
              padding: AppSpacing.lg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    names[observation.$2.skillId] ??
                        'Kỹ năng ${observation.$1 + 1}',
                    style: AppTypography.cardTitle(context),
                  ),
                  _gap,
                  Text(
                    '${observation.$2.correct}/${observation.$2.answered} câu đúng trong bài thăm dò',
                    style: AppTypography.bodyStrong(context),
                  ),
                ],
              ),
            ),
            _gap,
          ],
        ] else if (!published && !cancelled)
          const Notice(
            'Chưa đủ điều kiện công bố kết quả năng lực. Không suy ra đạt hoặc chưa đạt từ số câu đã trả lời.',
            tone: NoticeTone.warning,
          )
        else if (published) ...[
          const SectionTitle('Kết quả theo kỹ năng'),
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
                      'Ước lượng năng lực: ${r.theta!.toStringAsFixed(2)} · Độ chưa chắc chắn (SD): ${r.sd!.toStringAsFixed(2)}',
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
