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
        children: [
          const Notice('Tải lại để xác minh phiên trước khi tiếp tục.'),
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
    return AppPage(
      title: 'Biết mình\nđang ở đâu.',
      eyebrow: 'Đánh giá thích ứng',
      subtitle: 'Chọn phương án phù hợp nhất. Kết quả được tổng hợp khi phiên kết thúc.',
      children: [
        if (goal != null) ...[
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
          const SizedBox(height: 20),
        ],
        if (view.loading || view.busy) ...[
          const Center(child: CupertinoActivityIndicator()),
          const SizedBox(height: 16),
        ],
        if (view.error != null) ...[
          Notice(view.error!),
          const SizedBox(height: 12),
        ],
        if (view.retryPending) ...[
          const Notice(
            'Chưa xác nhận được thao tác vừa gửi. Thử lại giữ nguyên yêu cầu để tránh ghi nhận hai lần.',
          ),
          const SizedBox(height: 12),
          ActionButton(
            'Thử lại yêu cầu',
            onPressed: view.busy || view.loading ? null : controller.retry,
          ),
          const SizedBox(height: 12),
        ],
        if (session != null) ...[
          if (goal != null && session.goalId != goal.id) ...[
            const Notice(
              'Phiên này thuộc mục tiêu trước. Hãy hoàn tất hoặc hủy phiên trước khi bắt đầu mục tiêu mới.',
            ),
            const SizedBox(height: 16),
          ],
          if (!session.terminal) ...[
            MutedText(
              'Đã trả lời ${session.answeredCount} câu · ${session.status == 'PAUSED' ? 'Tạm dừng' : 'Đang đánh giá'}',
            ),
            const SizedBox(height: 16),
            if (session.status == 'PAUSED') ...[
              const Notice(
                'Phiên đang tạm dừng. Thời hạn của phiên vẫn giữ nguyên.',
              ),
              const SizedBox(height: 16),
              ActionButton(
                'Tiếp tục đánh giá',
                onPressed: disabled
                    ? null
                    : () => controller.transition('resume'),
              ),
            ] else if (session.question != null) ...[
              AssessmentQuestionCard(
                key: ValueKey('${session.id}:${session.question!.itemId}'),
                question: session.question!,
                disabled: disabled,
                submit: (id) => controller.answer(id),
              ),
              const SizedBox(height: 16),
              ActionButton(
                'Tạm dừng',
                secondary: true,
                onPressed: disabled
                    ? null
                    : () => controller.transition('pause'),
              ),
            ] else ...[
              const Notice('Chưa có câu hỏi đang phát hành.'),
              const SizedBox(height: 12),
              ActionButton(
                'Nhận câu tiếp theo',
                onPressed: disabled
                    ? null
                    : () => controller.transition('next'),
              ),
              const SizedBox(height: 12),
              ActionButton(
                'Kết thúc khi đủ điều kiện',
                secondary: true,
                onPressed: disabled
                    ? null
                    : () => _confirm(context, ref, 'finish'),
              ),
            ],
            const SizedBox(height: 12),
            ActionButton(
              'Hủy phiên',
              secondary: true,
              onPressed: disabled
                  ? null
                  : () => _confirm(context, ref, 'cancel'),
            ),
          ] else ...[
            AssessmentResultsCard(session: session, names: names),
            const SizedBox(height: 16),
            if (session.status == 'COMPLETED') ...[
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
              const SizedBox(height: 12),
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
          const SizedBox(height: 24),
          ActionButton('Chọn mục tiêu', onPressed: () => context.push('/goal')),
        ] else ...[
          readiness.when(
            loading: () => const Center(child: CupertinoActivityIndicator()),
            error: (e, s) => const Notice(
              'Chưa kiểm tra được điều kiện đánh giá. Vui lòng tải lại.',
            ),
            data: (v) =>
                Notice(v?.reason ?? 'Chưa có thông tin điều kiện đánh giá.'),
          ),
          const SizedBox(height: 20),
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
        const SizedBox(height: 16),
        ActionButton(
          'Lịch sử đánh giá',
          secondary: true,
          onPressed: () => context.push('/history'),
        ),
        const SizedBox(height: 16),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MutedText(
          'Hạn trả lời: ${q.expiresAt.toLocal().hour.toString().padLeft(2, '0')}:${q.expiresAt.toLocal().minute.toString().padLeft(2, '0')} · Máy chủ kiểm tra thời hạn.',
        ),
        const SizedBox(height: 8),
        Text(
          'Câu ${q.number}',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Text(
          q.stem,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        if (q.codeSnippet != null) ...[
          const SizedBox(height: 16),
          PaperCard(child: Text(q.codeSnippet!)),
        ],
        const SizedBox(height: 20),
        for (final option in q.options) ...[
          Semantics(
            selected: selected == option.id,
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
              color: AppColors.resolve(
                context,
                selected == option.id ? AppColors.tint : AppColors.surface,
              ),
              onPressed: widget.disabled
                  ? null
                  : () => setState(() => selected = option.id),
              child: Row(
                children: [
                  Icon(
                    selected == option.id
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.circle,
                    size: 21,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      option.text,
                      style: TextStyle(
                        color: AppColors.resolve(context, AppColors.ink),
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 10),
        ActionButton(
          'Gửi câu trả lời',
          onPressed: widget.disabled || selected == null
              ? null
              : () => widget.submit(selected!),
        ),
        const SizedBox(height: 12),
        const MutedText(
          'Đáp án và lời giải không hiển thị trong phiên đánh giá.',
        ),
      ],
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        session.status == 'CANCELLED' ? 'Phiên đã hủy' : 'Đã hoàn tất phiên',
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      MutedText('Đã ghi nhận ${session.answeredCount} câu trả lời.'),
      const SizedBox(height: 16),
      if (!session.resultAvailable ||
          session.status != 'COMPLETED' ||
          session.measurementMode != 'CALIBRATED')
        const Notice(
          'Chưa đủ điều kiện công bố kết quả năng lực. Không suy ra đạt hoặc chưa đạt từ số câu đã trả lời.',
        )
      else ...[
        if (session.measurementMode == 'EXPLORATORY')
          const Notice(
            'Kết quả thăm dò; không coi là kết luận năng lực chính thức.',
          ),
        for (final r in session.results) ...[
          PaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  names[r.skillId] ??
                      'Kỹ năng ${session.results.indexOf(r) + 1}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(switch (r.status) {
                  'MET' => 'Đạt mục tiêu',
                  'BELOW' => 'Chưa đạt mục tiêu',
                  _ => 'Chưa đủ bằng chứng',
                }),
                MutedText('${r.evidenceCount} lượt trả lời'),
                if (r.theta != null && r.sd != null)
                  MutedText(
                    'Ước lượng: ${r.theta!.toStringAsFixed(2)} · Độ bất định SD: ${r.sd!.toStringAsFixed(2)}',
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    ],
  );
}
