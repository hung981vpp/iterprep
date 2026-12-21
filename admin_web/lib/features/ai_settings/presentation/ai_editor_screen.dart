import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/auth_providers.dart';
import '../ai_settings_providers.dart';
import '../domain/ai_forms.dart';
import '../domain/ai_models.dart';
import 'ai_widgets.dart';

class AiEditorScreen extends ConsumerStatefulWidget {
  const AiEditorScreen({
    super.key,
    required this.mode,
    this.target,
    this.purpose = 'GENERATION',
    this.parent,
  });
  final String mode, purpose;
  final AiRecord? target, parent;
  @override
  ConsumerState<AiEditorScreen> createState() => _AiEditorState();
}

class _AiEditorState extends ConsumerState<AiEditorScreen> {
  late final fields = aiFormFields(widget.mode, widget.purpose);
  late final controllers = {
    for (final f in fields) f.key: TextEditingController(),
  };
  final providerKey = aiUuid(), indexKey = aiUuid();
  String key = aiUuid();
  String? error;
  Map<String, dynamic>? preview;

  @override
  void initState() {
    super.initState();
    final previous = widget.parent;
    if (previous != null) {
      for (final k in [
        'base_url',
        'model',
        'adapter',
        'profile',
        'credential_id',
        'data_scope',
      ]) {
        if (controllers.containsKey(k)) controllers[k]!.text = previous.text(k);
      }
    }
    if (controllers.containsKey('source_id') && widget.target != null) {
      controllers['source_id']!.text = widget.target!.id;
    }
  }

  void clearSecrets() {
    for (final f in fields.where((f) => f.type == 'secret')) {
      controllers[f.key]!.clear();
    }
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.clear();
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> body() {
    final input = validateAiFields(fields, {
      for (final e in controllers.entries) e.key: e.value.text,
    });
    if (widget.mode == 'create-provider') {
      final url = Uri.tryParse(input['base_url']);
      if (url == null ||
          url.scheme != 'https' ||
          url.host.isEmpty ||
          url.userInfo.isNotEmpty ||
          url.hasQuery ||
          url.hasFragment) {
        throw const FormatException(
          'Cần base URL HTTPS không có userinfo, query hoặc fragment.',
        );
      }
      final mode = input.remove('credential_mode');
      final bearer = input.remove('bearer'),
          vendor = input.remove('vendor'),
          credentialId = input.remove('credential_id');
      if (mode == 'reuse' && credentialId == null) {
        throw const FormatException('Cần credential ID để dùng lại khóa.');
      }
      if (mode == 'reuse' && (bearer != null || vendor != null)) {
        throw const FormatException(
          'Không nhập khóa mới khi dùng lại credential.',
        );
      }
      final sec = {
        'id': input.remove('security_id'),
        'version': input.remove('security_version'),
        'sha256': input.remove('security_sha256'),
        'environment': input.remove('environment'),
      };
      final limits = {for (final f in limitFields) f.key: input.remove(f.key)};
      if (input['adapter'] != 'OPENAI_CHAT_COMPLETIONS_V1') {
        input.remove('chat_token_parameter');
      }
      return {
        ...input,
        'purpose': widget.purpose,
        'provider_key': widget.parent?.text('provider_key') ?? providerKey,
        if (widget.parent != null) 'parent_id': widget.parent!.id,
        'credential': mode == 'reuse'
            ? {'mode': 'reuse', 'id': credentialId}
            : {'mode': 'replace', 'bearer': bearer, 'vendor': vendor},
        'security_policy_ref': sec,
        'limits': limits,
        'reason': 'ADMIN_PROVIDER_REVISION',
      };
    }
    if (widget.mode == 'test') {
      if (input['deadline_seconds'] > 300) {
        throw const FormatException('Deadline không vượt 300 giây.');
      }
      final embeddingProbe = input['probe_kind'].toString().startsWith(
        'EMBEDDING',
      );
      if (embeddingProbe != (widget.purpose == 'EMBEDDING')) {
        throw const FormatException('Probe phải cùng mục đích của provider.');
      }
      return {...input, 'reason': 'ADMIN_EXPLICIT_PROVIDER_TEST'};
    }
    if (widget.mode == 'verify') {
      return {
        'security_policy_ref': {
          'id': input.remove('security_id'),
          'version': input.remove('security_version'),
          'sha256': input.remove('security_sha256'),
          'environment': input.remove('environment'),
        },
        ...input,
        'reason': 'ADMIN_SCOPED_PROVIDER_VERIFICATION',
      };
    }
    if (widget.mode == 'create-config') {
      return {...input, 'reason': 'ADMIN_CONFIG_DRAFT'};
    }
    if (widget.mode == 'build') {
      if (input['mode'] == 'COPY_ONLY' && input['reuse_index_id'] == null) {
        throw const FormatException('COPY_ONLY cần index gốc.');
      }
      return {...input, 'index_key': indexKey};
    }
    if (widget.mode == 'validate-index') {
      return {...input, 'expected_sha256': widget.target!.text('sha256')};
    }
    if (widget.mode == 'bind-index') {
      final t = widget.target!;
      final proofs = {
        for (final purpose in ['generation', 'embedding'])
          '${purpose}_verification': {
            'id': input.remove('${purpose}_verification_id'),
            'version': input.remove('${purpose}_verification_version'),
            'sha256': input.remove('${purpose}_verification_sha256'),
            'environment': t.text('environment'),
          },
      };
      return {
        ...input,
        ...proofs,
        'index': {
          'id': t.id,
          'version': t.number('version'),
          'sha256': t.text('sha256'),
          'environment': t.text('environment'),
          'corpus_sha256': t.text('corpus_sha256'),
          'space_id': t.text('embedding_space_id'),
          'space_sha256': t.text('space_sha256'),
        },
      };
    }
    return input;
  }

  Future<void> submit({bool previewOnly = false}) async {
    final actor = ref.read(adminUserIdProvider);
    final session = ref.read(adminSessionProvider);
    final repository = ref.read(aiSettingsRepositoryProvider);
    Map<String, dynamic> data;
    try {
      data = body();
    } on FormatException catch (e) {
      clearSecrets();
      setState(() => error = e.message);
      return;
    }
    if (widget.mode == 'build' && !previewOnly) {
      if (preview == null) {
        setState(() => error = 'Cần xem trước corpus trước khi tạo build.');
        return;
      }
      data['expected_corpus_sha256'] = preview!['corpus_sha256'];
    }
    if (!previewOnly &&
        !await confirmAction(
          context,
          widget.mode == 'test' ? 'Gửi tác vụ kiểm tra?' : 'Xác nhận thay đổi?',
          widget.mode == 'test'
              ? 'Đây là tác vụ backend có reservation và deadline tường minh. Worker chỉ được thực thi khi operator cấp quyền/ngân sách phù hợp. Không tự xác minh hay activate provider.'
              : widget.mode == 'validate-index'
              ? 'Chỉ chấp nhận nếu đã có review chất lượng retrieval phù hợp. Thao tác này không activate AI.'
              : 'Tạo thay đổi có phiên bản theo các tham chiếu đã nhập. Không tự activate AI.',
        )) {
      if (mounted) clearSecrets();
      data.clear();
      return;
    }
    if (!mounted ||
        actor != ref.read(adminUserIdProvider) ||
        !identical(session, ref.read(adminSessionProvider)) ||
        !identical(repository, ref.read(aiSettingsRepositoryProvider))) {
      data.clear();
      return;
    }
    setState(() => error = null);
    final result = await ref.read(aiCommandsProvider.notifier).run<Object>((
      r,
    ) async {
      if (previewOnly) return r.preview(data);
      return r.command(widget.mode, data, key: key, id: widget.target?.id);
    });
    if (mounted) clearSecrets();
    data.clear();
    if (!mounted) return;
    if (result is Map<String, dynamic>) {
      setState(() => preview = result);
    }
    if (result is AiRecord) {
      final path = switch (widget.mode) {
        'create-provider' => 'providers',
        'verify' => 'providers',
        'test' => 'jobs',
        'build' => 'builds',
        'validate-index' => 'indexes',
        _ => 'configs',
      };
      context.go('/settings/ai/$path/${result.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(adminUserIdProvider, (old, next) {
      if (old != next) {
        clearSecrets();
        for (final c in controllers.values) {
          c.clear();
        }
      }
    });
    ref.listen(aiAdminProvider, (old, next) {
      if (!next) clearSecrets();
    });
    final command = ref.watch(aiCommandsProvider);
    final title = switch (widget.mode) {
      'verify' => 'Xác minh exact evidence bằng signed grant',
      'create-provider' =>
        widget.parent == null
            ? 'Provider ${aiLabel(widget.purpose)} mới'
            : 'Revision mới / rotation credential',
      'test' => 'Kiểm tra hợp đồng provider',
      'create-config' => 'Bản nháp vận hành',
      'build' => 'Xem trước và tạo reindex',
      'validate-index' => 'Chấp nhận chất lượng index',
      _ => 'Gắn index vào bản nháp',
    };
    final radius = BorderRadius.circular(AdminRadius.input);
    final fill = AdminColors.resolve(
      context,
      !command.busy ? AdminColors.inputSurface : AdminColors.disabledFill,
    );
    final border = AdminColors.resolve(
      context,
      !command.busy ? AdminColors.borderStrong : AdminColors.disabledBorder,
    );
    final ring = AdminColors.resolve(context, AdminColors.primary);
    final ink = AdminColors.resolve(
      context,
      !command.busy ? AdminColors.ink : AdminColors.disabledInk,
    );
    return AiPageFrame(
      title: title,
      children: [
        if (widget.mode == 'create-provider') ...[
          const AiNotice(
            'Khóa chỉ được gửi tới backend IterPrep qua phiên Admin. Không đọc lại khóa đã lưu; lỗi hoặc đóng biểu mẫu sẽ xóa ô khóa. Mỗi revision cần đầy đủ giới hạn được operator cho phép.',
          ),
          if (widget.purpose == 'GENERATION' && widget.parent == null)
            Padding(
              padding: const EdgeInsets.only(bottom: AdminSpacing.md),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AiButton(
                  'Điền ứng viên Xingchi / gpt-6-luna',
                  onPressed: command.busy
                      ? null
                      : () {
                          setState(() {
                            controllers['base_url']!.text =
                                'https://api.xingchiapi.com/v1';
                            controllers['model']!.text = 'gpt-6-luna';
                            controllers['adapter']!.text =
                                'OPENAI_RESPONSES_V1';
                            controllers['profile']!.text =
                                'XINGCHI_RESPONSES_V1';
                          });
                        },
                ),
              ),
            ),
        ],
        if (widget.mode == 'build')
          const AiNotice(
            'COPY_ONLY không tạo provider call mới. Chỉ hỗ trợ copy từ index gốc một hop; không suy luận tương đương từ model hoặc dimensions. Xem trước không gọi provider.',
          ),
        AiCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final f in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: AdminSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(f.label, style: AdminTypography.bodyStrong(context)),
                      const SizedBox(height: AdminSpacing.sm),
                      if (f.choices != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: AiButton(
                            f.choices![controllers[f.key]!.text] ?? 'Chọn…',
                            key: ValueKey('ai-choice-${f.key}'),
                            onPressed: command.busy
                                ? null
                                : () async {
                                    final picked = await chooseValue(
                                      context,
                                      f.label,
                                      f.choices!,
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        controllers[f.key]!.text = picked;
                                        preview = null;
                                        key = aiUuid();
                                      });
                                    }
                                  },
                          ),
                        )
                      else
                        ShadInput(
                          key: ValueKey('ai-field-${f.key}'),
                          controller: controllers[f.key],
                          enabled: !command.busy,
                          placeholder: f.optional
                              ? Text(
                                  'Không bắt buộc',
                                  style: AdminTypography.body(context).copyWith(
                                    color: AdminColors.resolve(
                                      context,
                                      AdminColors.disabledInk,
                                    ),
                                  ),
                                )
                              : null,
                          obscureText: f.type == 'secret',
                          autocorrect: false,
                          enableSuggestions: false,
                          maxLines: f.type == 'uuids' ? 3 : 1,
                          maxLength: f.type == 'secret' ? 8192 : 2048,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          style: AdminTypography.body(context)
                              .copyWith(color: ink),
                          cursorColor: ring,
                          decoration: ShadDecoration(
                            color: fill,
                            border: ShadBorder.all(
                              color: border,
                              width: 1,
                              radius: radius,
                            ),
                            focusedBorder: ShadBorder.all(
                              color: ring,
                              width: 1.6,
                              radius: radius,
                            ),
                            secondaryFocusedBorder: ShadBorder.none,
                            disableSecondaryBorder: true,
                          ),
                          onChanged: (_) {
                            if (preview != null) setState(() => preview = null);
                          },
                        ),
                    ],
                  ),
                ),
              if (error != null)
                AdminToastNotice(error!, tone: AdminNoticeTone.error),
              if (command.error != null)
                AdminToastNotice(command.error!, tone: AdminNoticeTone.error),
              if (command.busy)
                Padding(
                  padding: const EdgeInsets.only(bottom: AdminSpacing.md),
                  child: Center(
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AdminColors.resolve(
                          context,
                          AdminColors.primary,
                        ),
                      ),
                    ),
                  ),
                ),
              Wrap(
                spacing: AdminSpacing.md,
                runSpacing: AdminSpacing.md,
                children: [
                  if (widget.mode == 'build')
                    AiButton(
                      'Xem trước corpus',
                      onPressed: command.busy
                          ? null
                          : () => submit(previewOnly: true),
                    ),
                  AiButton(
                    widget.mode == 'test' ? 'Gửi yêu cầu kiểm tra' : 'Xác nhận',
                    primary: true,
                    onPressed:
                        command.busy ||
                            widget.mode == 'build' && preview == null
                        ? null
                        : submit,
                  ),
                  AiButton(
                    'Hủy',
                    onPressed: command.busy
                        ? null
                        : () {
                            clearSecrets();
                            context.go('/settings/ai');
                          },
                  ),
                ],
              ),
            ],
          ),
        ),
        if (preview case final p?)
          AiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AdminSectionHeader(
                  kicker: 'KẾT QUẢ XEM TRƯỚC',
                  title: 'Corpus đã xem trước',
                ),
                AiMeta('SHA-256', '${p['corpus_sha256']}'),
                AiMeta('Tổng chunk', '${p['expected_count']}'),
                AiMeta(
                  'Vector copy / cần embed',
                  '${p['copy_count']} / ${p['embed_count']}',
                ),
                AiMeta('Provider calls dự kiến', '${p['planned_calls']}'),
              ],
            ),
          ),
      ],
    );
  }
}
