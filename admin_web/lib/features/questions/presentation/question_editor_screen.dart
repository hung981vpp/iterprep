import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
          title: 'Soạn câu hỏi',
          children: [
            FeedbackPanel(
              'Câu hỏi nguồn chuyên gia cần tài khoản chuyên gia biên soạn.',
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
            title: 'Sửa bản nháp',
            children: [Text('Đang tải câu hỏi…')],
          ),
          error: (e, s) => AdminPage(
            title: 'Sửa bản nháp',
            children: [
              FeedbackPanel(
                errorMessage(e),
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
                  title: 'Phiên bản đã khóa',
                  children: [
                    FeedbackPanel(
                      'Tạo phiên bản mới để chỉnh sửa nội dung này.',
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
    return AdminPage(
      title: widget.original == null ? 'Soạn câu hỏi' : 'Sửa bản nháp',
      subtitle: 'Lưu bản nháp trước. Gửi kiểm duyệt là thao tác riêng.',
      children: [
        if (error != null) FeedbackPanel(error!),
        if (command.error != null) FeedbackPanel(command.error!),
        if (skills.hasError || techs.hasError)
          FeedbackPanel(
            'Chưa tải được danh mục.',
            onRetry: () {
              ref.invalidate(catalogProvider);
            },
          ),
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  AdminButton(
                    'Kỹ năng: ${skillRows.where((s) => s.id == skill).firstOrNull?.name ?? 'Chưa chọn'}',
                    secondary: true,
                    onPressed: command.busy
                        ? null
                        : () async {
                            final v = await chooseValue(
                              context,
                              'Chọn kỹ năng',
                              {
                                for (final s in skillRows)
                                  if (s.active) s.id: s.name,
                              },
                            );
                            if (v != null && mounted) setState(() => skill = v);
                          },
                  ),
                  AdminButton(
                    'Cấp độ: ${levelLabels[level]}',
                    secondary: true,
                    onPressed: command.busy
                        ? null
                        : () async {
                            final v = await chooseValue(
                              context,
                              'Chọn cấp độ',
                              levelLabels,
                            );
                            if (v != null && mounted) setState(() => level = v);
                          },
                  ),
                  AdminButton(
                    'Thêm công nghệ',
                    secondary: true,
                    onPressed: command.busy
                        ? null
                        : () async {
                            final v = await chooseValue(
                              context,
                              'Chọn công nghệ',
                              {
                                for (final t in techRows)
                                  if (t.active &&
                                      !technologies.contains(t.code))
                                    t.code: t.name,
                              },
                            );
                            if (v != null && mounted) {
                              setState(() => technologies.add(v));
                            }
                          },
                  ),
                ],
              ),
              for (final t in technologies.toList())
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      techRows.where((x) => x.code == t).firstOrNull?.name ?? t,
                    ),
                    CupertinoButton(
                      onPressed: command.busy
                          ? null
                          : () => setState(() => technologies.remove(t)),
                      child: const Text('Bỏ công nghệ'),
                    ),
                  ],
                ),
              const SizedBox(height: 16),
              LabeledField(
                'Mã họ câu hỏi',
                controller: family,
                enabled: widget.original == null && !command.busy,
              ),
              LabeledField(
                'Mục tiêu kiến thức',
                controller: objective,
                maxLines: 2,
                enabled: !command.busy,
              ),
              LabeledField(
                'Nội dung câu hỏi',
                controller: stem,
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
        for (final choice in choices)
          Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LabeledField(
                  'Phương án ${choice.id}',
                  controller: choice.text,
                  maxLines: 3,
                  enabled: !command.busy,
                ),
                AdminButton(
                  correct == choice.id
                      ? '${choice.id} là đáp án đúng'
                      : 'Chọn ${choice.id} làm đáp án đúng',
                  secondary: correct != choice.id,
                  onPressed: command.busy
                      ? null
                      : () => setState(() => correct = choice.id),
                ),
                const SizedBox(height: 12),
                LabeledField(
                  'Giải thích phương án ${choice.id}',
                  controller: choice.why,
                  maxLines: 3,
                  enabled: !command.busy,
                ),
                if (correct != choice.id)
                  LabeledField(
                    'Nhãn hiểu sai ${choice.id}',
                    controller: choice.misconception,
                    enabled: !command.busy,
                  ),
                if (choices.length > 2)
                  AdminButton(
                    'Bỏ phương án ${choice.id}',
                    secondary: true,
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
          ),
        if (choices.length < 8)
          AdminButton(
            'Thêm phương án',
            secondary: true,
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
        const SizedBox(height: 16),
        Paper(
          child: LabeledField(
            'Giải thích đáp án đúng',
            controller: explanation,
            maxLines: 5,
            enabled: !command.busy,
          ),
        ),
        for (final source in sources)
          Paper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (source.original?.chunkId != null)
                  Text('Nguồn nội bộ: ${source.original!.chunkId}')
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
                AdminButton(
                  'Bỏ nguồn',
                  secondary: true,
                  onPressed: command.busy
                      ? null
                      : () {
                          setState(() => sources.remove(source));
                          source.dispose();
                        },
                ),
              ],
            ),
          ),
        AdminButton(
          'Thêm nguồn tham khảo',
          secondary: true,
          onPressed: command.busy || sources.length >= 30
              ? null
              : () => setState(() => sources.add(_SourceFields())),
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            AdminButton(
              'Xem trước',
              secondary: true,
              onPressed: () => setState(() => preview = !preview),
            ),
            AdminButton(
              'Lưu bản nháp',
              busy: command.busy,
              onPressed: () async {
                final value = draft;
                if (!RegExp(
                  r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
                ).hasMatch(value.familyKey)) {
                  setState(
                    () => error = 'Mã họ câu hỏi cần đúng định dạng UUID.',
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
        const SizedBox(height: 24),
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
