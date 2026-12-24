import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/account_provider.dart';
import '../../content/domain/content_models.dart' show levelLabels;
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
    final fromReviews = GoRouterState.of(context).uri.path
        .startsWith('/reviews/');
    return AdminPage(
      isForm: true,
      maxWidth: double.infinity,
      title: 'Chi tiết câu hỏi',
      actions: [
        AdminButton(
          fromReviews ? 'Về kiểm duyệt' : 'Về ngân hàng câu hỏi',
          secondary: true,
          leading: const Icon(LucideIcons.arrowLeft, size: 15),
          onPressed: () => context.go(fromReviews ? '/reviews' : '/questions'),
        ),
      ],
      children: [
        if (command.error != null)
          AdminToastNotice(command.error!, tone: AdminNoticeTone.error),
        ...data.when(
          loading: () => [
            const AdminSkeleton.detail(label: 'Đang tải câu hỏi…'),
          ],
          error: (e, s) => [
            FeedbackPanel(
              errorMessage(e),
              tone: AdminNoticeTone.error,
              onRetry: () => ref.invalidate(questionProvider(id)),
            ),
          ],
          data: (q) => [
            Padding(
              padding: const EdgeInsets.only(bottom: AdminSpacing.lg),
              child: Wrap(
                spacing: AdminSpacing.sm,
                runSpacing: AdminSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(q.skillName, style: KiteText.of(context).large),
                  KiteBadge(levelLabels[q.level] ?? q.level),
                  KiteBadge('Phiên bản ${q.version}'),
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
            ),
            if (q.scope == 'RESEARCH')
              const FeedbackPanel(
                'Câu hỏi chỉ dùng cho nghiên cứu, không dùng để đánh giá năng lực chính thức.',
                tone: AdminNoticeTone.warning,
              ),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide =
                    constraints.maxWidth >= 1000 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 21;
                final mainWidth = wide
                    ? constraints.maxWidth - 344
                    : constraints.maxWidth;
                // Keep both subtrees in the same slots when resizing, including the review draft.
                return Wrap(
                  spacing: 24,
                  children: [
                    SizedBox(
                      width: mainWidth,
                      child: Column(
                        key: const ValueKey('question-detail-content'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          QuestionPreview(
                            title: 'Nội dung câu hỏi',
                            stem: q.stem,
                            choices: q.choices,
                            correct: q.correct,
                            explanation: q.explanation,
                            code: q.code,
                          ),
                          _sources(context, q),
                          if (expert && q.status == 'IN_REVIEW' && !q.retired)
                            QuestionReviewForm(
                              key: ValueKey('${q.id}:${q.revision}'),
                              item: q,
                            ),
                          if (!expert && q.status == 'IN_REVIEW')
                            const FeedbackPanel(
                              'Cần quyền chuyên gia để duyệt câu hỏi.',
                              tone: AdminNoticeTone.info,
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: wide ? 320 : constraints.maxWidth,
                      child: Column(
                        key: const ValueKey('question-detail-sidebar'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _metadata(context, q),
                          _actions(context, ref, q, expert, command.busy),
                          _history(context, q),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _metadata(BuildContext context, QuestionItem q) => Paper(
    title: const Text('Thông tin câu hỏi'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Nguồn gốc', style: KiteText.of(context).muted),
        const SizedBox(height: 6),
        Text(
          q.origin == 'AI'
              ? 'Do AI soạn. Cần chuyên gia kiểm tra trước khi sử dụng.'
              : 'Chuyên gia biên soạn.',
        ),
        if (q.technologies.isNotEmpty) ...[
          const SizedBox(height: AdminSpacing.lg),
          Text('Công nghệ', style: KiteText.of(context).muted),
          const SizedBox(height: AdminSpacing.sm),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final t in q.technologies) KiteBadge(t)],
          ),
        ],
        const SizedBox(height: AdminSpacing.lg),
        Text('Nhóm câu hỏi', style: KiteText.of(context).muted),
        const SizedBox(height: 6),
        SelectableText(
          q.familyKey,
          style: AdminTypography.code(context).copyWith(fontSize: 12),
        ),
        const SizedBox(height: AdminSpacing.lg),
        Divider(height: 1, color: KiteColors.of(context).border),
        const SizedBox(height: AdminSpacing.lg),
        Text(
          'Thông số dùng để đánh giá: ${q.parameterCount} phiên bản. Duyệt nội dung không đồng nghĩa với đủ điều kiện đánh giá năng lực.',
          style: KiteText.of(context).muted.copyWith(fontSize: 12, height: 1.6),
        ),
      ],
    ),
  );

  Widget _actions(
    BuildContext context,
    WidgetRef ref,
    QuestionItem q,
    bool expert,
    bool busy,
  ) => Paper(
    title: const Text('Thao tác'),
    child: Wrap(
      spacing: AdminSpacing.sm,
      runSpacing: AdminSpacing.sm,
      children: [
        if (expert &&
            !q.retired &&
            q.scope == 'OPERATIONAL' &&
            q.origin == 'AI' &&
            q.status == 'APPROVED')
          AdminButton(
            'Duyệt để dùng cho luyện tập',
            secondary: true,
            leading: const Icon(LucideIcons.send, size: 15),
            onPressed: () => context.go('/questions/$id/practice-release'),
          ),
        if (q.editable)
          AdminButton(
            'Sửa bản nháp',
            leading: const Icon(LucideIcons.pencil, size: 15),
            onPressed: busy ? null : () => context.go('/questions/$id/edit'),
          ),
        AdminButton(
          'Tạo phiên bản mới',
          secondary: true,
          busy: busy,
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
            busy: busy,
            leading: const Icon(LucideIcons.badgeCheck, size: 15),
            onPressed: () =>
                ref.read(questionCommandsProvider.notifier).action(q, 'submit'),
          ),
        AdminButton(
          'Ngừng sử dụng',
          secondary: true,
          busy: busy,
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
  );

  Widget _sources(BuildContext context, QuestionItem q) => Paper(
    title: const Text('Nguồn tham khảo'),
    trailing: KiteBadge('${q.sources.length} nguồn'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (q.sources.isEmpty)
          const FeedbackPanel(
            'Chưa có nguồn. Bổ sung nguồn trước khi gửi kiểm duyệt.',
            tone: AdminNoticeTone.warning,
          ),
        for (var i = 0; i < q.sources.length; i++) ...[
          if (i > 0) Divider(height: 32, color: KiteColors.of(context).border),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 12),
                child: Icon(
                  LucideIcons.bookOpen,
                  size: 18,
                  color: KiteColors.of(context).mutedForeground,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      q.sources[i].title ?? 'Tham chiếu nguồn nội bộ',
                      style: KiteText.of(context).small,
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      q.sources[i].url ??
                          'Mã đoạn tài liệu: ${q.sources[i].chunkId}',
                      style: AdminTypography.code(context)
                          .copyWith(fontSize: 12, height: 1.6),
                    ),
                    if (q.sources[i].licenseNote != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        q.sources[i].licenseNote!,
                        style: KiteText.of(context).muted
                            .copyWith(fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _history(BuildContext context, QuestionItem q) => Paper(
    title: const Text('Lịch sử'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Lịch sử phiên bản', style: KiteText.of(context).muted),
        const SizedBox(height: AdminSpacing.sm),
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
        const SizedBox(height: AdminSpacing.lg),
        Divider(height: 1, color: KiteColors.of(context).border),
        const SizedBox(height: AdminSpacing.lg),
        Text('Lịch sử kiểm duyệt', style: KiteText.of(context).muted),
        const SizedBox(height: AdminSpacing.sm),
        if (q.reviews.isEmpty)
          Text(
            'Chưa có quyết định kiểm duyệt nào.',
            style: KiteText.of(context).muted.copyWith(fontSize: 12),
          ),
        for (final r in q.reviews)
          Padding(
            padding: const EdgeInsets.only(top: AdminSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${const {'APPROVE': 'Chấp nhận', 'REVISE': 'Yêu cầu chỉnh sửa', 'REJECT': 'Từ chối'}[r.decision] ?? r.decision} · ${r.date}',
                  style: KiteText.of(context).small,
                ),
                const SizedBox(height: 6),
                Text(
                  r.reason,
                  style: KiteText.of(context).muted.copyWith(height: 1.6),
                ),
              ],
            ),
          ),
      ],
    ),
  );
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
    return Paper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSectionHeader(
            kicker: 'THẨM ĐỊNH NỘI DUNG',
            title: 'Phiếu kiểm duyệt chuyên gia',
            subtitle: 'Kiểm tra câu hỏi và các đáp án. Điểm nhận xét không thay thế dữ liệu về độ khó của câu hỏi.',
          ),
          Wrap(
            spacing: AdminSpacing.sm,
            runSpacing: AdminSpacing.sm,
            children: [
              AdminDropdown(
                'Phù hợp: ${relevance ?? 'Chưa chọn'}',
                value: relevance?.toString(),
                choices: {for (var i = 1; i <= 4; i++) '$i': '$i / 4'},
                onChanged: command.busy
                    ? null
                    : (v) => setState(() => relevance = int.parse(v)),
              ),
              AdminDropdown(
                'Rõ ràng: ${clarity ?? 'Chưa chọn'}',
                value: clarity?.toString(),
                choices: {for (var i = 1; i <= 4; i++) '$i': '$i / 4'},
                onChanged: command.busy
                    ? null
                    : (v) => setState(() => clarity = int.parse(v)),
              ),
              AdminDropdown(
                'Chất lượng đáp án sai: ${quality ?? 'Chưa chọn'}',
                value: quality?.toString(),
                choices: {for (var i = 1; i <= 4; i++) '$i': '$i / 4'},
                onChanged: command.busy
                    ? null
                    : (v) => setState(() => quality = int.parse(v)),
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
            label: 'Đã kiểm tra nhóm câu hỏi và nội dung trùng lặp',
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
              AdminDropdown(
                'Quyết định: ${const {'APPROVE': 'Chấp nhận', 'REJECT': 'Từ chối', 'REVISE': 'Yêu cầu chỉnh sửa'}[decision] ?? 'Chưa chọn'}',
                value: decision,
                choices: const {
                  'APPROVE': 'Chấp nhận',
                  'REJECT': 'Từ chối',
                  'REVISE': 'Yêu cầu chỉnh sửa',
                },
                onChanged: command.busy
                    ? null
                    : (v) => setState(() => decision = v),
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
