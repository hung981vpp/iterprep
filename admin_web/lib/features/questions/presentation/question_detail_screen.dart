import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';

import '../../../core/theme/admin_theme.dart';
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
      eyebrow: 'CHUYÊN GIA NỘI DUNG · NGÂN HÀNG CÂU HỎI',
      title: 'Chi tiết câu hỏi',
      actions: [
        AdminButton(
          'Về ngân hàng câu hỏi',
          secondary: true,
          leading: const Icon(LucideIcons.arrowLeft, size: 15),
          onPressed: () => context.go('/questions'),
        ),
      ],
      children: [
        if (command.error != null)
          AdminToastNotice(command.error!, tone: AdminNoticeTone.error),
        ...data.when(
          loading: () => [const AdminSkeleton(label: 'Đang tải câu hỏi…')],
          error: (e, s) => [
            FeedbackPanel(
              errorMessage(e),
              tone: AdminNoticeTone.error,
              onRetry: () => ref.invalidate(questionProvider(id)),
            ),
          ],
          data: (q) => [
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: AdminSpacing.sm,
                    runSpacing: AdminSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${q.skillName} · ${q.level} · Phiên bản ${q.version} · ${questionStatuses[q.retired ? 'RETIRED' : q.status]}',
                        style: AdminTypography.cardTitle(context),
                      ),
                      AdminStatusBadge(
                        questionStatuses[q.retired ? 'RETIRED' : q.status] ??
                            q.status,
                        tone: q.retired
                            ? AdminStatusTone.neutral
                            : switch (q.status) {
                                'APPROVED' => AdminStatusTone.success,
                                'IN_REVIEW' => AdminStatusTone.info,
                                'DRAFT' => AdminStatusTone.accent,
                                'REJECTED' => AdminStatusTone.error,
                                _ => AdminStatusTone.neutral,
                              },
                      ),
                    ],
                  ),
                  const SizedBox(height: AdminSpacing.md),
                  Text(
                    'Họ câu hỏi: ${q.familyKey}',
                    style: AdminTypography.code(context),
                  ),
                  const SizedBox(height: AdminSpacing.sm),
                  Text(
                    q.origin == 'AI'
                        ? 'Nguồn gốc: AI biên soạn, cần thẩm định độc lập.'
                        : 'Nguồn gốc: chuyên gia biên soạn.',
                    style: AdminTypography.body(context),
                  ),
                  if (q.scope == 'RESEARCH') ...[
                    const SizedBox(height: AdminSpacing.sm),
                    const FeedbackPanel(
                      'Phạm vi nghiên cứu. Không được đưa vào đánh giá năng lực chính thức.',
                      tone: AdminNoticeTone.warning,
                    ),
                  ],
                  const SizedBox(height: AdminSpacing.xs),
                  Text(
                    'Số phiên bản tham số đo: ${q.parameterCount}. Phê duyệt nội dung không tự tạo tham số.',
                    style: AdminTypography.caption(context),
                  ),
                  const SizedBox(height: AdminSpacing.lg),
                  Divider(
                    height: 1,
                    color: AdminColors.resolve(context, AdminColors.line),
                  ),
                  const SizedBox(height: AdminSpacing.lg),
                  Wrap(
                    spacing: AdminSpacing.sm,
                    runSpacing: AdminSpacing.sm,
                    children: [
                      if (expert &&
                          !q.retired &&
                          q.scope == 'OPERATIONAL' &&
                          q.origin == 'AI' &&
                          q.status == 'APPROVED')
                        AdminButton(
                          'Thẩm định phát hành luyện tập',
                          secondary: true,
                          leading: const Icon(LucideIcons.send, size: 15),
                          onPressed: () =>
                              context.go('/questions/$id/practice-release'),
                        ),
                      if (q.editable)
                        AdminButton(
                          'Sửa bản nháp',
                          leading: const Icon(LucideIcons.pencil, size: 15),
                          onPressed: command.busy
                              ? null
                              : () => context.go('/questions/$id/edit'),
                        ),
                      AdminButton(
                        'Tạo phiên bản mới',
                        secondary: true,
                        busy: command.busy,
                        leading: const Icon(LucideIcons.copy, size: 15),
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
                          leading: const Icon(LucideIcons.badgeCheck, size: 15),
                          onPressed: () => ref
                              .read(questionCommandsProvider.notifier)
                              .action(q, 'submit'),
                        ),
                      AdminButton(
                        'Ngừng sử dụng',
                        secondary: true,
                        busy: command.busy,
                        leading: const Icon(LucideIcons.archive, size: 15),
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
                  const AdminSectionHeader(
                    kicker: 'DẪN CHỨNG',
                    title: 'Nguồn tham khảo',
                  ),
                  if (q.sources.isEmpty)
                    const FeedbackPanel(
                      'Chưa có nguồn. Bổ sung nguồn trước khi gửi kiểm duyệt.',
                      tone: AdminNoticeTone.warning,
                    ),
                  for (final s in q.sources)
                    Container(
                      margin: const EdgeInsets.only(bottom: AdminSpacing.sm),
                      padding: const EdgeInsets.all(AdminSpacing.md),
                      decoration: BoxDecoration(
                        color: AdminColors.resolve(
                          context,
                          AdminColors.inputSurface,
                        ),
                        borderRadius: BorderRadius.circular(AdminRadius.input),
                        border: Border.all(
                          color: AdminColors.resolve(context, AdminColors.line),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.title ?? 'Tham chiếu nguồn nội bộ',
                            style: AdminTypography.bodyStrong(context),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.url ?? 'Chunk: ${s.chunkId}',
                            style: AdminTypography.code(context)
                                .copyWith(fontSize: 12.5),
                          ),
                          if (s.licenseNote != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              s.licenseNote!,
                              style: AdminTypography.caption(context),
                            ),
                          ],
                        ],
                      ),
                    ),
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
                tone: AdminNoticeTone.info,
              ),
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AdminSectionHeader(
                    kicker: 'LỊCH SỬ',
                    title: 'Lịch sử phiên bản',
                  ),
                  Wrap(
                    spacing: AdminSpacing.sm,
                    runSpacing: AdminSpacing.sm,
                    children: [
                      for (final v in q.history)
                        AdminButton(
                          'v${v.version} · ${questionStatuses[v.status]}',
                          secondary: v.id != q.id,
                          compact: true,
                          onPressed: () => context.go('/questions/${v.id}'),
                        ),
                    ],
                  ),
                  const SizedBox(height: AdminSpacing.xl),
                  Text(
                    'Lịch sử kiểm duyệt',
                    style: AdminTypography.cardTitle(context)
                        .copyWith(fontSize: 16),
                  ),
                  const SizedBox(height: AdminSpacing.sm),
                  if (q.reviews.isEmpty)
                    Text(
                      'Chưa có quyết định kiểm duyệt nào.',
                      style: AdminTypography.caption(context),
                    ),
                  for (final r in q.reviews)
                    Container(
                      margin: const EdgeInsets.only(top: AdminSpacing.sm),
                      padding: const EdgeInsets.all(AdminSpacing.md),
                      decoration: BoxDecoration(
                        color: AdminColors.resolve(
                          context,
                          AdminColors.inputSurface,
                        ),
                        borderRadius: BorderRadius.circular(AdminRadius.input),
                        border: Border.all(
                          color: AdminColors.resolve(context, AdminColors.line),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${r.decision} · ${r.date}',
                            style: AdminTypography.bodyStrong(context),
                          ),
                          const SizedBox(height: 4),
                          Text(r.reason, style: AdminTypography.body(context)),
                        ],
                      ),
                    ),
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
          const AdminSectionHeader(
            kicker: 'THẨM ĐỊNH NỘI DUNG',
            title: 'Phiếu kiểm duyệt chuyên gia',
            subtitle: 'Đánh giá nội dung và phương án. Các điểm này không phải độ khó IRT.',
          ),
          Wrap(
            spacing: AdminSpacing.sm,
            runSpacing: AdminSpacing.sm,
            children: [
              AdminButton(
                'Phù hợp: ${relevance ?? 'Chưa chọn'}',
                secondary: true,
                compact: true,
                onPressed: command.busy
                    ? null
                    : () => rate('Mức phù hợp', (v) => relevance = v),
              ),
              AdminButton(
                'Rõ ràng: ${clarity ?? 'Chưa chọn'}',
                secondary: true,
                compact: true,
                onPressed: command.busy
                    ? null
                    : () => rate('Độ rõ ràng', (v) => clarity = v),
              ),
              AdminButton(
                'Phương án nhiễu: ${quality ?? 'Chưa chọn'}',
                secondary: true,
                compact: true,
                onPressed: command.busy
                    ? null
                    : () => rate('Chất lượng nhiễu', (v) => quality = v),
              ),
            ],
          ),
          const SizedBox(height: AdminSpacing.lg),
          AdminSwitch(
            label: 'Đã xác nhận đáp án đúng',
            value: keyConfirmed,
            onChanged: command.busy
                ? null
                : (v) => setState(() => keyConfirmed = v),
          ),
          AdminSwitch(
            label: 'Đã đối chiếu nguồn',
            value: sourceChecked,
            onChanged: command.busy
                ? null
                : (v) => setState(() => sourceChecked = v),
          ),
          AdminSwitch(
            label: 'Đã kiểm tra họ câu hỏi và trùng lặp',
            value: familyChecked,
            onChanged: command.busy
                ? null
                : (v) => setState(() => familyChecked = v),
          ),
          const SizedBox(height: AdminSpacing.md),
          LabeledField(
            'Nhận xét và căn cứ',
            controller: reason,
            maxLines: 4,
            enabled: !command.busy,
          ),
          Wrap(
            spacing: AdminSpacing.md,
            runSpacing: AdminSpacing.md,
            children: [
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
              AdminButton(
                'Lưu quyết định',
                busy: command.busy,
                leading: const Icon(LucideIcons.check, size: 15),
                onPressed: () async {
                  if (decision == null ||
                      relevance == null ||
                      clarity == null ||
                      quality == null) {
                    setState(
                      () => error = 'Chọn quyết định và ba mức đánh giá.',
                    );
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
          if (error != null) ...[
            const SizedBox(height: AdminSpacing.md),
            AdminToastNotice(error!, tone: AdminNoticeTone.error),
          ],
        ],
      ),
    );
  }
}
