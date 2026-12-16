import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/account_provider.dart';
import '../domain/question_models.dart';
import '../question_providers.dart';
import 'question_preview.dart';

class QuestionDetailScreen extends ConsumerWidget {
  const QuestionDetailScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(questionProvider(id)),
        command = ref.watch(questionCommandsProvider);
    final expert =
        ref.watch(adminAccountProvider).asData?.value?.canPublish ?? false;
    return AdminPage(
      title: 'Chi tiết câu hỏi',
      children: [
        if (command.error != null) FeedbackPanel(command.error!),
        ...data.when(
          loading: () => [const Text('Đang tải câu hỏi…')],
          error: (e, s) => [
            FeedbackPanel(
              errorMessage(e),
              onRetry: () => ref.invalidate(questionProvider(id)),
            ),
          ],
          data: (q) => [
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${q.skillName} · ${q.level} · Phiên bản ${q.version} · ${questionStatuses[q.retired ? 'RETIRED' : q.status]}',
                  ),
                  const SizedBox(height: 12),
                  Text('Họ câu hỏi: ${q.familyKey}'),
                  const SizedBox(height: 12),
                  Text(
                    q.origin == 'AI'
                        ? 'Nguồn gốc: AI biên soạn, cần thẩm định độc lập.'
                        : 'Nguồn gốc: chuyên gia biên soạn.',
                  ),
                  if (q.scope == 'RESEARCH')
                    const Text(
                      'Phạm vi nghiên cứu. Không được đưa vào đánh giá năng lực chính thức.',
                    ),
                  Text(
                    'Số phiên bản tham số đo: ${q.parameterCount}. Phê duyệt nội dung không tự tạo tham số.',
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      if (expert &&
                          !q.retired &&
                          q.scope == 'OPERATIONAL' &&
                          q.origin == 'AI' &&
                          q.status == 'APPROVED')
                        AdminButton(
                          'Thẩm định phát hành luyện tập',
                          secondary: true,
                          onPressed: () =>
                              context.go('/questions/$id/practice-release'),
                        ),
                      if (q.editable)
                        AdminButton(
                          'Sửa bản nháp',
                          onPressed: command.busy
                              ? null
                              : () => context.go('/questions/$id/edit'),
                        ),
                      AdminButton(
                        'Tạo phiên bản mới',
                        secondary: true,
                        busy: command.busy,
                        onPressed: q.retired
                            ? null
                            : () async {
                                final result = await ref
                                    .read(questionCommandsProvider.notifier)
                                    .action(q, 'clone');
                                if (result != null && context.mounted) {
                                  context.go('/questions/${result.id}/edit');
                                }
                              },
                      ),
                      if (q.editable)
                        AdminButton(
                          'Gửi kiểm duyệt',
                          secondary: true,
                          busy: command.busy,
                          onPressed: () => ref
                              .read(questionCommandsProvider.notifier)
                              .action(q, 'submit'),
                        ),
                      AdminButton(
                        'Ngừng sử dụng',
                        secondary: true,
                        busy: command.busy,
                        onPressed: q.retired
                            ? null
                            : () async {
                                if (await confirmAction(
                                  context,
                                  'Ngừng sử dụng câu hỏi?',
                                  'Giữ nguyên phiên bản và lịch sử; không cấp câu này cho phiên mới.',
                                )) {
                                  if (context.mounted) {
                                    await ref
                                        .read(questionCommandsProvider.notifier)
                                        .action(q, 'retire');
                                  }
                                }
                              },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            QuestionPreview(
              stem: q.stem,
              choices: q.choices,
              correct: q.correct,
              explanation: q.explanation,
              code: q.code,
            ),
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Nguồn tham khảo',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (q.sources.isEmpty)
                    const Text(
                      'Chưa có nguồn. Bổ sung nguồn trước khi gửi kiểm duyệt.',
                    ),
                  for (final s in q.sources) ...[
                    const SizedBox(height: 12),
                    Text(s.title ?? 'Tham chiếu nguồn nội bộ'),
                    Text(s.url ?? 'Chunk: ${s.chunkId}'),
                    if (s.licenseNote != null) Text(s.licenseNote!),
                  ],
                ],
              ),
            ),
            if (expert && q.status == 'IN_REVIEW' && !q.retired)
              QuestionReviewForm(
                key: ValueKey('${q.id}:${q.revision}'),
                item: q,
              ),
            if (!expert && q.status == 'IN_REVIEW')
              const FeedbackPanel(
                'Chỉ chuyên gia được ghi quyết định kiểm duyệt.',
              ),
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Lịch sử phiên bản',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  for (final v in q.history)
                    CupertinoButton(
                      onPressed: () => context.go('/questions/${v.id}'),
                      child: Text(
                        'v${v.version} · ${questionStatuses[v.status]}',
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'Lịch sử kiểm duyệt',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  for (final r in q.reviews) ...[
                    const SizedBox(height: 12),
                    Text('${r.decision} · ${r.date}'),
                    Text(r.reason),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class QuestionReviewForm extends ConsumerStatefulWidget {
  const QuestionReviewForm({super.key, required this.item});
  final QuestionItem item;
  @override
  ConsumerState<QuestionReviewForm> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<QuestionReviewForm> {
  final reason = TextEditingController();
  String? decision, error;
  int? relevance, clarity, quality;
  bool keyConfirmed = false, sourceChecked = false, familyChecked = false;
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final command = ref.watch(questionCommandsProvider);
    Widget check(String label, bool value, ValueChanged<bool> update) => Row(
      children: [
        Expanded(child: Text(label)),
        CupertinoSwitch(value: value, onChanged: command.busy ? null : update),
      ],
    );
    Future<void> rate(String title, ValueChanged<int> update) async {
      final value = await chooseValue(context, title, {
        for (var i = 1; i <= 4; i++) '$i': '$i / 4',
      });
      if (value != null && mounted) setState(() => update(int.parse(value)));
    }

    return Paper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Phiếu kiểm duyệt chuyên gia',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          const Text(
            'Đánh giá nội dung và phương án. Các điểm này không phải độ khó IRT.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              AdminButton(
                'Phù hợp: ${relevance ?? 'Chưa chọn'}',
                secondary: true,
                onPressed: command.busy
                    ? null
                    : () => rate('Mức phù hợp', (v) => relevance = v),
              ),
              AdminButton(
                'Rõ ràng: ${clarity ?? 'Chưa chọn'}',
                secondary: true,
                onPressed: command.busy
                    ? null
                    : () => rate('Độ rõ ràng', (v) => clarity = v),
              ),
              AdminButton(
                'Phương án nhiễu: ${quality ?? 'Chưa chọn'}',
                secondary: true,
                onPressed: command.busy
                    ? null
                    : () => rate('Chất lượng nhiễu', (v) => quality = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          check(
            'Đã xác nhận đáp án đúng',
            keyConfirmed,
            (v) => setState(() => keyConfirmed = v),
          ),
          check(
            'Đã đối chiếu nguồn',
            sourceChecked,
            (v) => setState(() => sourceChecked = v),
          ),
          check(
            'Đã kiểm tra họ câu hỏi và trùng lặp',
            familyChecked,
            (v) => setState(() => familyChecked = v),
          ),
          const SizedBox(height: 12),
          LabeledField(
            'Nhận xét và căn cứ',
            controller: reason,
            maxLines: 4,
            enabled: !command.busy,
          ),
          AdminButton(
            'Quyết định: ${const {'APPROVE': 'Chấp nhận', 'REJECT': 'Từ chối', 'REVISE': 'Yêu cầu chỉnh sửa'}[decision] ?? 'Chưa chọn'}',
            secondary: true,
            onPressed: command.busy
                ? null
                : () async {
                    final v = await chooseValue(
                      context,
                      'Quyết định kiểm duyệt',
                      {
                        'APPROVE': 'Chấp nhận',
                        'REJECT': 'Từ chối',
                        'REVISE': 'Yêu cầu chỉnh sửa',
                      },
                    );
                    if (v != null && mounted) setState(() => decision = v);
                  },
          ),
          if (error != null) FeedbackPanel(error!),
          const SizedBox(height: 16),
          AdminButton(
            'Lưu quyết định',
            busy: command.busy,
            onPressed: () async {
              if (decision == null ||
                  relevance == null ||
                  clarity == null ||
                  quality == null) {
                setState(() => error = 'Chọn quyết định và ba mức đánh giá.');
                return;
              }
              final draft = ReviewDraft(
                decision: decision!,
                reason: reason.text,
                keyConfirmed: keyConfirmed,
                sourceChecked: sourceChecked,
                familyChecked: familyChecked,
                relevance: relevance!,
                clarity: clarity!,
                distractorQuality: quality!,
              );
              if (draft.error != null) {
                setState(() => error = draft.error);
                return;
              }
              setState(() => error = null);
              await ref
                  .read(questionCommandsProvider.notifier)
                  .action(widget.item, 'reviews', review: draft);
            },
          ),
        ],
      ),
    );
  }
}
