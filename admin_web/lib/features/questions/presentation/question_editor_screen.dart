import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/account_provider.dart';
import '../../content/content_providers.dart';
import '../../content/domain/content_models.dart';
import '../domain/question_models.dart';
import '../question_providers.dart';
import 'question_preview.dart';

class QuestionEditorScreen extends ConsumerWidget {
  const QuestionEditorScreen({super.key, this.id});
  final String? id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (id == null) {
      if (ref.watch(adminAccountProvider).asData?.value?.canPublish != true) {
        return const AdminPage(
          eyebrow: 'CHUYÊN GIA NỘI DUNG · SOẠN CÂU HỎI',
          title: 'Soạn câu hỏi',
          children: [
            FeedbackPanel(
              'Câu hỏi nguồn chuyên gia cần tài khoản chuyên gia biên soạn.',
              tone: AdminNoticeTone.warning,
            ),
          ],
        );
      }
      return const QuestionEditorForm();
    }
    return ref
        .watch(questionProvider(id!))
        .when(
          loading: () => const AdminPage(
            eyebrow: 'CHUYÊN GIA NỘI DUNG · SỬA BẢN NHÁP',
            title: 'Sửa bản nháp',
            children: [AdminSkeleton(label: 'Đang tải câu hỏi…')],
          ),
          error: (e, s) => AdminPage(
            eyebrow: 'CHUYÊN GIA NỘI DUNG · SỬA BẢN NHÁP',
            title: 'Sửa bản nháp',
            children: [
              FeedbackPanel(
                errorMessage(e),
                tone: AdminNoticeTone.error,
                onRetry: () => ref.invalidate(questionProvider(id!)),
              ),
            ],
          ),
          data: (q) => q.editable
              ? QuestionEditorForm(
                  key: ValueKey('${q.id}:${q.revision}'),
                  original: q,
                )
              : const AdminPage(
                  eyebrow: 'CHUYÊN GIA NỘI DUNG · NGÂN HÀNG CÂU HỎI',
                  title: 'Phiên bản đã khóa',
                  children: [
                    FeedbackPanel(
                      'Tạo phiên bản mới để chỉnh sửa nội dung này.',
                      tone: AdminNoticeTone.warning,
                    ),
                  ],
                ),
        );
  }
}

class _ChoiceFields {
  _ChoiceFields(
    this.id, {
    String value = '',
    String explanation = '',
    String tag = '',
  }) : text = TextEditingController(text: value),
       why = TextEditingController(text: explanation),
       misconception = TextEditingController(text: tag);
  final String id;
  final TextEditingController text, why, misconception;
  QuestionChoice get value => QuestionChoice(
    id,
    text.text,
    explanation: why.text,
    tag: misconception.text,
  );
  void dispose() {
    text.dispose();
    why.dispose();
    misconception.dispose();
  }
}

class _SourceFields {
  _SourceFields([this.original])
    : title = TextEditingController(text: original?.title ?? ''),
      url = TextEditingController(text: original?.url ?? ''),
      license = TextEditingController(text: original?.licenseNote ?? '');
  final QuestionSource? original;
  final TextEditingController title, url, license;
  QuestionSource? get value => original?.chunkId != null
      ? original
      : title.text.trim().isEmpty &&
            url.text.trim().isEmpty &&
            license.text.trim().isEmpty
      ? null
      : QuestionSource(
          title: title.text.trim(),
          url: url.text.trim(),
          licenseNote: license.text.trim(),
          locator: original?.locator,
          note: original?.note,
        );
  void dispose() {
    title.dispose();
    url.dispose();
    license.dispose();
  }
}

class QuestionEditorForm extends ConsumerStatefulWidget {
  const QuestionEditorForm({super.key, this.original});
  final QuestionItem? original;
  @override
  ConsumerState<QuestionEditorForm> createState() => _EditorState();
}

class _EditorState extends ConsumerState<QuestionEditorForm> {
  late final TextEditingController stem, code, explanation, family, objective;
  late final List<_ChoiceFields> choices;
  late final List<_SourceFields> sources;
  String skill = '', level = 'FRESHER', correct = '';
  final technologies = <String>{};
  String? error;
  bool preview = false;

  @override
  void initState() {
    super.initState();
    final q = widget.original;
    stem = TextEditingController(text: q?.stem ?? '');
    code = TextEditingController(text: q?.code ?? '');
    explanation = TextEditingController(text: q?.explanation ?? '');
    objective = TextEditingController(text: q?.objective ?? '');
    family = TextEditingController(
      text: q?.familyKey ?? ref.read(newQuestionFamilyProvider),
    );
    skill = q?.skillId ?? '';
    level = q?.level ?? 'FRESHER';
    correct = q?.correct ?? '';
    technologies.addAll(q?.technologies ?? []);
    choices = q == null
        ? [
            for (final id in ['A', 'B', 'C', 'D']) _ChoiceFields(id),
          ]
        : [
            for (final c in q.choices)
              _ChoiceFields(
                c.id,
                value: c.text,
                explanation: c.explanation,
                tag: c.tag,
              ),
          ];
    sources = q == null || q.sources.isEmpty
        ? [_SourceFields()]
        : [for (final s in q.sources) _SourceFields(s)];
  }

  @override
  void dispose() {
    for (final c in [stem, code, explanation, family, objective]) {
      c.dispose();
    }
    for (final c in choices) {
      c.dispose();
    }
    for (final s in sources) {
      s.dispose();
    }
    super.dispose();
  }

  QuestionDraft get draft => QuestionDraft(
    skillId: skill,
    level: level,
    technologies: technologies.toList(),
    familyKey: family.text.trim(),
    stem: stem.text,
    choices: [for (final c in choices) c.value],
    correct: correct,
    explanation: explanation.text,
    sources: [for (final s in sources) ?s.value],
    code: code.text,
    objective: objective.text,
    expectedDifficulty: widget.original?.expectedDifficulty,
    researchSkill: widget.original?.researchSkill,
    externalId: widget.original?.externalId,
  );

  @override
  Widget build(BuildContext context) {
    final command = ref.watch(questionCommandsProvider);
    final skills = ref.watch(catalogProvider(CatalogKind.skill));
    final techs = ref.watch(catalogProvider(CatalogKind.technology));
    final skillRows = skills.asData?.value ?? [],
        techRows = techs.asData?.value ?? [];
    return AdminEditorPage(
      icon: LucideIcons.notebookPen,
      summary: 'Soạn đề bài, các phương án và phần giải thích trước khi gửi kiểm duyệt.',
      notes: const [
        'Chọn một đáp án đúng và giải thích vì sao các phương án còn lại chưa phù hợp.',
        'Đính kèm nguồn có quyền sử dụng. Lưu nháp không đồng nghĩa với được đưa vào đánh giá.',
      ],
      title: widget.original == null ? 'Soạn câu hỏi' : 'Sửa bản nháp',
      subtitle: 'Lưu bản nháp trước. Gửi kiểm duyệt là thao tác riêng.',
      actions: [
        AdminButton(
          'Về ngân hàng câu hỏi',
          secondary: true,
          leading: const Icon(LucideIcons.arrowLeft, size: 15),
          onPressed: command.busy ? null : () => context.go('/questions'),
        ),
      ],
      children: [
        if (error != null)
          AdminToastNotice(error!, tone: AdminNoticeTone.error),
        if (command.error != null)
          AdminToastNotice(command.error!, tone: AdminNoticeTone.error),
        if (skills.hasError || techs.hasError)
          FeedbackPanel(
            'Chưa tải được danh mục.',
            tone: AdminNoticeTone.error,
            onRetry: () {
              ref.invalidate(catalogProvider);
            },
          ),
        AdminFormGrid(
          minColumnWidth: 440,
          children: [
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AdminSectionHeader(title: 'Phân loại câu hỏi'),
                  AdminFormGrid(
                    minColumnWidth: 220,
                    children: [
                      KiteField(
                        label: 'Kỹ năng',
                        child: AdminDropdown(
                          skillRows
                                  .where((s) => s.id == skill)
                                  .firstOrNull
                                  ?.name ??
                              'Chưa chọn',
                          expand: true,
                          value: skill,
                          choices: {
                            for (final s in skillRows)
                              if (s.active) s.id: s.name,
                          },
                          onChanged: command.busy
                              ? null
                              : (v) => setState(() => skill = v),
                        ),
                      ),
                      KiteField(
                        label: 'Cấp độ',
                        child: AdminDropdown(
                          levelLabels[level]!,
                          expand: true,
                          value: level,
                          choices: levelLabels,
                          onChanged: command.busy
                              ? null
                              : (v) => setState(() => level = v),
                        ),
                      ),
                      KiteField(
                        label: 'Công nghệ',
                        child: AdminDropdown(
                          'Thêm công nghệ',
                          expand: true,
                          choices: {
                            for (final t in techRows)
                              if (t.active && !technologies.contains(t.code))
                                t.code: t.name,
                          },
                          leading: const Icon(LucideIcons.plus, size: 14),
                          onChanged: command.busy
                              ? null
                              : (v) => setState(() => technologies.add(v)),
                        ),
                      ),
                    ],
                  ),
                  if (technologies.isNotEmpty) ...[
                    const SizedBox(height: AdminSpacing.md),
                    Wrap(
                      spacing: AdminSpacing.sm,
                      runSpacing: AdminSpacing.sm,
                      children: [
                        for (final t in technologies.toList())
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AdminColors.resolve(
                                context,
                                AdminColors.tint,
                              ),
                              borderRadius: BorderRadius.circular(
                                AdminRadius.input,
                              ),
                              border: Border.all(
                                color: AdminColors.resolve(
                                  context,
                                  AdminColors.line,
                                ),
                              ),
                            ),
                            child: Wrap(
                              spacing: AdminSpacing.sm,
                              runSpacing: AdminSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  techRows
                                          .where((x) => x.code == t)
                                          .firstOrNull
                                          ?.name ??
                                      t,
                                  style: AdminTypography.bodyStrong(context)
                                      .copyWith(fontSize: 13),
                                ),
                                AdminButton(
                                  'Bỏ công nghệ',
                                  ghost: true,
                                  compact: true,
                                  onPressed: command.busy
                                      ? null
                                      : () => setState(
                                          () => technologies.remove(t),
                                        ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: AdminSpacing.lg),
                  LabeledField(
                    'Mã nhóm câu hỏi',
                    helper: 'Dùng để nhóm các phiên bản và câu hỏi tương tự. Mã theo định dạng UUID.',
                    controller: family,
                    enabled: widget.original == null && !command.busy,
                  ),
                  LabeledField(
                    'Mục tiêu kiến thức',
                    controller: objective,
                    maxLines: 2,
                    enabled: !command.busy,
                  ),
                ],
              ),
            ),
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AdminSectionHeader(title: 'Đề bài và đoạn mã'),
                  LabeledField(
                    'Nội dung câu hỏi',
                    controller: stem,
                    minLines: 6,
                    maxLines: 7,
                    enabled: !command.busy,
                  ),
                  LabeledField(
                    'Đoạn mã (nếu có)',
                    controller: code,
                    maxLines: 7,
                    enabled: !command.busy,
                  ),
                ],
              ),
            ),
          ],
        ),
        const AdminSectionHeader(title: 'Các phương án và giải thích nhiễu'),
        AdminFormGrid(
          minColumnWidth: 420,
          children: [
            for (final choice in choices)
              Paper(
                borderColor: correct == choice.id
                    ? AdminColors.successBorder
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: AdminSpacing.sm,
                      runSpacing: AdminSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AdminStatusBadge(
                          correct == choice.id
                              ? 'Phương án ${choice.id} · Đáp án đúng'
                              : 'Phương án ${choice.id}',
                          tone: correct == choice.id
                              ? AdminStatusTone.success
                              : AdminStatusTone.neutral,
                        ),
                        if (choices.length > 2)
                          AdminButton(
                            'Bỏ phương án ${choice.id}',
                            secondary: true,
                            compact: true,
                            leading: const Icon(LucideIcons.x, size: 14),
                            onPressed: command.busy
                                ? null
                                : () {
                                    setState(() {
                                      choices.remove(choice);
                                      if (correct == choice.id) correct = '';
                                    });
                                    choice.dispose();
                                  },
                          ),
                      ],
                    ),
                    const SizedBox(height: AdminSpacing.md),
                    LabeledField(
                      'Phương án ${choice.id}',
                      controller: choice.text,
                      maxLines: 3,
                      enabled: !command.busy,
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AdminButton(
                        correct == choice.id
                            ? '${choice.id} là đáp án đúng'
                            : 'Chọn ${choice.id} làm đáp án đúng',
                        secondary: correct != choice.id,
                        compact: true,
                        leading: Icon(
                          correct == choice.id
                              ? LucideIcons.circleCheck
                              : LucideIcons.circle,
                          size: 14,
                        ),
                        onPressed: command.busy
                            ? null
                            : () => setState(() => correct = choice.id),
                      ),
                    ),
                    const SizedBox(height: AdminSpacing.md),
                    LabeledField(
                      'Giải thích phương án ${choice.id}',
                      controller: choice.why,
                      maxLines: 3,
                      enabled: !command.busy,
                    ),
                    if (correct != choice.id)
                      LabeledField(
                        'Hiểu nhầm có thể gặp · ${choice.id}',
                        controller: choice.misconception,
                        enabled: !command.busy,
                      ),
                  ],
                ),
              ),
          ],
        ),
        if (choices.length < 8)
          Padding(
            padding: const EdgeInsets.only(bottom: AdminSpacing.lg),
            child: Align(
              alignment: Alignment.centerLeft,
              child: AdminButton(
                'Thêm phương án',
                secondary: true,
                leading: const Icon(LucideIcons.plus, size: 15),
                onPressed: command.busy
                    ? null
                    : () => setState(() {
                        final id = [
                          'A',
                          'B',
                          'C',
                          'D',
                          'E',
                          'F',
                          'G',
                          'H',
                        ].firstWhere((id) => !choices.any((c) => c.id == id));
                        choices.add(_ChoiceFields(id));
                      }),
              ),
            ),
          ),
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AdminSectionHeader(title: 'Giải thích đáp án đúng'),
              LabeledField(
                'Giải thích đáp án đúng',
                controller: explanation,
                maxLines: 5,
                enabled: !command.busy,
              ),
            ],
          ),
        ),
        const AdminSectionHeader(title: 'Dẫn chứng và ghi chú bản quyền'),
        AdminFormGrid(
          minColumnWidth: 420,
          children: [
            for (final source in sources)
              Paper(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (source.original?.chunkId != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AdminSpacing.md),
                        child: Text(
                          'Mã đoạn tài liệu nội bộ: ${source.original!.chunkId}',
                          style: AdminTypography.code(context),
                        ),
                      )
                    else ...[
                      LabeledField(
                        'Tên nguồn',
                        controller: source.title,
                        enabled: !command.busy,
                      ),
                      LabeledField(
                        'URL nguồn',
                        controller: source.url,
                        enabled: !command.busy,
                      ),
                      LabeledField(
                        'Ghi chú sử dụng nguồn',
                        controller: source.license,
                        maxLines: 2,
                        enabled: !command.busy,
                      ),
                    ],
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AdminButton(
                        'Bỏ nguồn',
                        secondary: true,
                        compact: true,
                        leading: const Icon(LucideIcons.trash2, size: 14),
                        onPressed: command.busy
                            ? null
                            : () {
                                setState(() => sources.remove(source));
                                source.dispose();
                              },
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: AdminButton(
            'Thêm nguồn tham khảo',
            secondary: true,
            leading: const Icon(LucideIcons.plus, size: 15),
            onPressed: command.busy || sources.length >= 30
                ? null
                : () => setState(() => sources.add(_SourceFields())),
          ),
        ),
        const SizedBox(height: AdminSpacing.xl),
        AdminEditorActions(
          children: [
            AdminButton(
              'Hủy',
              secondary: true,
              onPressed: command.busy ? null : () => context.go('/questions'),
            ),
            AdminButton(
              'Xem trước',
              secondary: true,
              leading: Icon(
                preview ? LucideIcons.eyeOff : LucideIcons.eye,
                size: 15,
              ),
              onPressed: () => setState(() => preview = !preview),
            ),
            AdminButton(
              'Lưu bản nháp',
              busy: command.busy,
              leading: const Icon(LucideIcons.save, size: 15),
              onPressed: () async {
                final value = draft;
                if (!RegExp(
                  r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
                ).hasMatch(value.familyKey)) {
                  setState(
                    () => error = 'Mã nhóm câu hỏi cần đúng định dạng UUID (36 ký tự, gồm chữ, số và dấu gạch nối).',
                  );
                  return;
                }
                if (value.error != null) {
                  setState(() => error = value.error);
                  return;
                }
                setState(() => error = null);
                final saved = await ref
                    .read(questionCommandsProvider.notifier)
                    .save(value, previous: widget.original);
                if (saved != null && context.mounted) {
                  context.go('/questions/${saved.id}');
                }
              },
            ),
          ],
        ),
        if (preview)
          QuestionPreview(
            stem: stem.text,
            choices: draft.choices,
            correct: correct,
            explanation: explanation.text,
            code: code.text,
          ),
      ],
    );
  }
}
