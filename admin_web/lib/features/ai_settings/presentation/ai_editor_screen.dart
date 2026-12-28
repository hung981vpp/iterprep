import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../core/network/admin_api.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/auth_providers.dart';
import '../ai_settings_providers.dart';
import '../domain/ai_forms.dart';
import '../domain/ai_models.dart';
import 'ai_widgets.dart';
import 'ai_model_input.dart';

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
  String? connectionMessage;
  Map<String, dynamic>? preview;
  final advanced = ShadAccordionController<String>();

  @override
  void initState() {
    super.initState();
    if (widget.mode == 'create-provider') {
      for (final entry in {
        'data_scope': 'OPERATIONAL',
        'adapter': widget.purpose == 'GENERATION'
            ? 'OPENAI_CHAT_COMPLETIONS_V1'
            : 'OPENAI_EMBEDDINGS_V1',
        'profile': 'STANDARD_V1',
        'bearer_mode': 'REQUIRED',
        'credential_mode': 'replace',
        if (widget.purpose == 'GENERATION')
          'chat_token_parameter': 'max_completion_tokens',
      }.entries) {
        controllers[entry.key]!.text = entry.value;
      }
    }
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
    for (final name in ['base_url', 'model', 'bearer']) {
      controllers[name]?.addListener(() {
        if (mounted && connectionMessage != null) {
          setState(() => connectionMessage = null);
        }
      });
    }
  }

  void clearSecrets() {
    if (widget.mode == 'create-provider') {
      ref.read(aiModelCatalogProvider.notifier).reset();
    }
    for (final f in fields.where((f) => f.type == 'secret')) {
      controllers[f.key]!.clear();
    }
  }

  void scheduleCatalog({bool immediate = false}) {
    if (widget.mode != 'create-provider') return;
    ref
        .read(aiModelCatalogProvider.notifier)
        .schedule(
          controllers['base_url']!.text.trim(),
          controllers['bearer']!.text.trim(),
          enabled:
              controllers['profile']!.text == 'STANDARD_V1' &&
              controllers['credential_mode']!.text == 'replace' &&
              ref
                      .read(aiObservationProvider(('policies', null)))
                      .asData
                      ?.value
                      .providerDefaults !=
                  null,
          immediate: immediate,
        );
  }

  @override
  void dispose() {
    connectionMessage = null;
    advanced.dispose();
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
      if (mode == 'replace' &&
          input['bearer_mode'] == 'REQUIRED' &&
          bearer == null) {
        throw const FormatException('Vui lòng nhập API key.');
      }
      if (mode == 'reuse' && credentialId == null) {
        throw const FormatException(
          'Nhập mã khóa truy cập để dùng lại khóa đã lưu.',
        );
      }
      if (mode == 'reuse' && (bearer != null || vendor != null)) {
        throw const FormatException(
          'Không nhập khóa mới khi chọn dùng lại khóa đã lưu.',
        );
      }
      final defaults = ref
          .read(aiObservationProvider(('policies', null)))
          .asData
          ?.value
          .providerDefaults;
      if (defaults == null) {
        throw const FormatException(
          'Máy chủ chưa có cấu hình kết nối AI hợp lệ.',
        );
      }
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
        'security_policy_ref': defaults.policyRef,
        'limits': defaults.limits,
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
        throw const FormatException(
          'Loại tác vụ kiểm tra phải phù hợp với dịch vụ AI đã chọn.',
        );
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
        throw const FormatException(
          'Chọn bộ dữ liệu tìm kiếm gốc để dùng lại.',
        );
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

  Future<void> checkConnection() async {
    final actor = ref.read(adminUserIdProvider);
    final session = ref.read(adminSessionProvider);
    final url = controllers['base_url']!.text.trim();
    final model = controllers['model']!.text.trim();
    final secret = controllers['bearer']!.text.trim();
    if (url.isEmpty || model.isEmpty || secret.isEmpty) {
      setState(() => error = 'Nhập địa chỉ API, model và API key để kiểm tra.');
      return;
    }
    setState(() {
      error = null;
      connectionMessage = null;
    });
    final result = await ref.read(aiCommandsProvider.notifier).run((r) async {
      final models = await r.discoverModels(url, secret);
      if (!models.contains(model)) {
        throw const ApiFailure(
          'Đã kết nối nhưng không tìm thấy model đã chọn.',
        );
      }
      return true;
    });
    if (!mounted ||
        actor != ref.read(adminUserIdProvider) ||
        !identical(session, ref.read(adminSessionProvider))) {
      return;
    }
    if (result == true) {
      setState(() => connectionMessage = 'Kết nối thành công.');
    } else {
      clearSecrets();
    }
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
      if (widget.mode == 'create-provider') advanced.value = ['advanced'];
      setState(() => error = e.message);
      return;
    }
    if (widget.mode == 'build' && !previewOnly) {
      if (preview == null) {
        setState(
          () =>
              error = 'Xem trước tập tài liệu trước khi tạo dữ liệu tìm kiếm.',
        );
        return;
      }
      data['expected_corpus_sha256'] = preview!['corpus_sha256'];
    }
    if (!previewOnly &&
        widget.mode != 'create-provider' &&
        !await confirmAction(
          context,
          widget.mode == 'test' ? 'Gửi tác vụ kiểm tra?' : 'Xác nhận thay đổi?',
          widget.mode == 'test'
              ? 'Máy chủ sẽ giữ chỗ hạn mức và áp dụng thời hạn đã nhập. Tác vụ chỉ được chạy khi có quyền và ngân sách phù hợp. Kiểm tra này không tự xác minh hoặc kích hoạt dịch vụ AI.'
              : widget.mode == 'validate-index'
              ? 'Chỉ chấp nhận khi chất lượng tìm kiếm đã được đánh giá và có bằng chứng phù hợp. Thao tác này không kích hoạt AI.'
              : 'Tạo phiên bản mới theo các mã đã nhập. Thao tác này không tự kích hoạt AI.',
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

  Widget field(
    AiField f,
    bool busy, {
    String? label,
    String? hint,
  }) => KiteField(
    label: label ?? f.label,
    hint: hint ?? f.hint,
    child: f.choices != null
        ? Align(
            alignment: Alignment.centerLeft,
            child: AdminDropdown(
              f.choices![controllers[f.key]!.text] ?? 'Chọn…',
              key: ValueKey('ai-choice-${f.key}'),
              expand: true,
              value: controllers[f.key]!.text,
              choices: f.choices!,
              onChanged: busy
                  ? null
                  : (picked) {
                      setState(() {
                        if (f.key == 'credential_mode' || f.key == 'profile') {
                          clearSecrets();
                        }
                        if (f.key == 'credential_mode' && picked == 'replace') {
                          controllers['credential_id']!.clear();
                        }
                        if (f.key == 'profile' && picked == 'STANDARD_V1') {
                          controllers['bearer_mode']!.text = 'REQUIRED';
                        }
                        if (f.key == 'profile' &&
                            picked == 'XINGCHI_RESPONSES_V1') {
                          controllers['adapter']!.text = 'OPENAI_RESPONSES_V1';
                        }
                        controllers[f.key]!.text = picked;
                        preview = null;
                        key = aiUuid();
                      });
                      if ({
                        'profile',
                        'credential_mode',
                        'bearer_mode',
                      }.contains(f.key)) {
                        scheduleCatalog();
                      }
                    },
            ),
          )
        : ShadInput(
            key: ValueKey('ai-field-${f.key}'),
            controller: controllers[f.key],
            enabled: !busy,
            placeholder:
                f.key == 'bearer' &&
                    controllers['bearer_mode']?.text == 'REQUIRED'
                ? const Text('Nhập API key')
                : f.optional
                ? const Text('Không bắt buộc')
                : null,
            obscureText: f.type == 'secret',
            autocorrect: false,
            enableSuggestions: false,
            maxLines: f.type == 'uuids' ? 3 : 1,
            maxLength: f.type == 'secret' ? 8192 : 2048,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            onChanged: (_) {
              if (f.key == 'base_url' || f.key == 'bearer') scheduleCatalog();
              if (preview != null) setState(() => preview = null);
            },
          ),
  );

  Widget providerGroup(String title, Set<String> keys, bool busy) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        title,
        style: KiteText.of(context).small.copyWith(fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: KiteSpace.md),
      AdminFormGrid(
        minColumnWidth: 320,
        children: [
          for (final f in fields.where((f) => keys.contains(f.key)))
            field(f, busy, label: f.key == 'profile' ? 'Chuẩn kết nối' : null),
        ],
      ),
    ],
  );

  Widget providerFields(bool busy, AsyncValue<AiObservation> configuration) {
    final reuse = controllers['credential_mode']!.text == 'reuse';
    final vendor = controllers['profile']!.text == 'XINGCHI_RESPONSES_V1';
    final adapter = fields.firstWhere((f) => f.key == 'adapter');
    final catalog = ref.watch(aiModelCatalogProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Kết nối API', style: KiteText.of(context).h4),
        const SizedBox(height: KiteSpace.lg),
        AdminFormGrid(
          minColumnWidth: 320,
          children: [
            field(
              fields.firstWhere((f) => f.key == 'base_url'),
              busy,
              label: 'Địa chỉ API',
              hint: 'Địa chỉ HTTPS, thường kết thúc bằng /v1.',
            ),
            KiteField(
              label: 'Model',
              hint: 'Chọn từ API hoặc nhập đúng tên model bạn muốn dùng.',
              child: AiModelInput(
                controller: controllers['model']!,
                models: catalog.models,
                loading: catalog.loading,
                enabled: !busy,
              ),
            ),
          ],
        ),
        if (!reuse)
          field(
            fields.firstWhere((f) => f.key == 'bearer'),
            busy,
            label: 'API key',
            hint: 'Chỉ gửi tới máy chủ, không thể xem lại sau khi lưu.',
          )
        else
          Text(
            'Đang dùng lại khóa đã lưu. Đổi trong thiết lập nâng cao.',
            style: KiteText.of(context).muted,
          ),
        if (!reuse && controllers['profile']!.text == 'STANDARD_V1')
          Padding(
            padding: const EdgeInsets.only(bottom: KiteSpace.md),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    catalog.loading
                        ? 'Đang lấy danh sách model…'
                        : catalog.message ??
                              (catalog.models.isEmpty
                                  ? 'Nhập địa chỉ API và API key để tự lấy danh sách model.'
                                  : '${catalog.models.length} model từ API. Bạn có thể tìm trong ô chọn.'),
                    style: KiteText.of(context).muted,
                  ),
                ),
                KiteTooltip(
                  message: 'Tải lại danh sách model',
                  child: ShadButton.ghost(
                    key: const ValueKey('ai-model-refresh'),
                    size: ShadButtonSize.sm,
                    onPressed:
                        busy ||
                            catalog.loading ||
                            controllers['bearer']!.text.isEmpty
                        ? null
                        : () => scheduleCatalog(immediate: true),
                    child: const Icon(LucideIcons.refreshCw, size: 15),
                  ),
                ),
              ],
            ),
          ),
        if (configuration.isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: KiteSpace.md),
            child: Text('Đang tải cấu hình máy chủ…'),
          )
        else if (configuration.asData?.value.providerDefaults == null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                configuration.hasError
                    ? 'Chưa tải được cấu hình máy chủ. Bạn thử lại nhé.'
                    : 'Máy chủ chưa thiết lập kết nối AI. Quy tắc và giới hạn cần được cấu hình ở máy chủ.',
                style: KiteText.of(context).muted,
              ),
              AiButton(
                'Tải lại cấu hình',
                onPressed: () =>
                    ref.invalidate(aiObservationProvider(('policies', null))),
              ),
            ],
          )
        else
          Text(
            'Quy tắc và giới hạn được lấy từ máy chủ.',
            style: KiteText.of(context).muted,
          ),
        ShadAccordion<String>(
          controller: advanced,
          maintainState: false,
          children: [
            ShadAccordionItem<String>(
              value: 'advanced',
              underlineTitleOnHover: false,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Thiết lập nâng cao', style: KiteText.of(context).small),
                  const SizedBox(height: KiteSpace.xs),
                  Text(
                    '${adapter.choices![controllers['adapter']!.text] ?? 'Chọn giao thức'} · ${reuse ? 'Dùng lại khóa' : 'Khóa mới'}',
                    style: KiteText.of(context).muted,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  providerGroup('Giao thức và xác thực', {
                    'data_scope',
                    'adapter',
                    'profile',
                    'credential_mode',
                    if (vendor) 'bearer_mode',
                    if (vendor && !reuse) 'vendor',
                    if (reuse) 'credential_id',
                    if (controllers['adapter']!.text ==
                        'OPENAI_CHAT_COMPLETIONS_V1')
                      'chat_token_parameter',
                    if (widget.purpose == 'EMBEDDING') ...{
                      'embedding_space_id',
                      'dimensions',
                      'dimensions_mode',
                    },
                  }, busy),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: KiteSpace.sm),
        Text(
          'Kiểm tra kết nối trước khi lưu để chắc chắn có model bạn cần.',
          style: KiteText.of(context).muted,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mode == 'create-provider') {
      ref.listen(aiObservationProvider(('policies', null)), (old, next) {
        if (next.asData?.value.providerDefaults != null &&
            old?.asData?.value.providerDefaults == null) {
          scheduleCatalog();
        }
      });
    }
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
    final configuration = widget.mode == 'create-provider'
        ? ref.watch(aiObservationProvider(('policies', null)))
        : null;
    final serverReady =
        widget.mode != 'create-provider' ||
        configuration?.asData?.value.providerDefaults != null;
    final title = switch (widget.mode) {
      'verify' => 'Xác minh bằng quyền và bằng chứng đã được cấp',
      'create-provider' =>
        widget.parent == null
            ? 'Thêm dịch vụ ${aiLabel(widget.purpose)}'
            : 'Tạo phiên bản và thay khóa truy cập',
      'test' => 'Kiểm tra kết nối và định dạng phản hồi',
      'create-config' => 'Bản nháp vận hành',
      'build' => 'Xem trước và tạo lại dữ liệu tìm kiếm',
      'validate-index' => 'Duyệt chất lượng dữ liệu tìm kiếm',
      _ => 'Gắn dữ liệu tìm kiếm vào bản nháp',
    };
    return AiPageFrame(
      isForm: true,
      title: title,
      children: [
        if (widget.mode == 'build')
          const AiNotice(
            'Chế độ chỉ dùng lại không gọi dịch vụ AI. Chỉ được lấy trực tiếp dữ liệu từ một bộ dữ liệu gốc đã xác minh; cùng mô hình hoặc số chiều chưa chứng minh hai bộ dữ liệu tương đương. Xem trước không gọi dịch vụ AI.',
          ),
        AiCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.mode == 'create-provider')
                providerFields(command.busy, configuration!)
              else
                AdminFormGrid(
                  minColumnWidth: 320,
                  children: [for (final f in fields) field(f, command.busy)],
                ),
              if (error != null)
                AdminToastNotice(error!, tone: AdminNoticeTone.error),
              if (command.error != null)
                AdminToastNotice(command.error!, tone: AdminNoticeTone.error),
              if (connectionMessage case final message?)
                AdminToastNotice(message, tone: AdminNoticeTone.success),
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
              AdminEditorActions(
                children: [
                  AiButton(
                    'Hủy',
                    onPressed: command.busy
                        ? null
                        : () {
                            clearSecrets();
                            context.go('/settings/ai');
                          },
                  ),
                  if (widget.mode == 'build')
                    AiButton(
                      'Xem trước tập tài liệu',
                      onPressed: command.busy
                          ? null
                          : () => submit(previewOnly: true),
                    ),
                  if (widget.mode == 'create-provider')
                    AiButton(
                      'Kiểm tra kết nối',
                      onPressed: command.busy ? null : checkConnection,
                    ),
                  AiButton(
                    widget.mode == 'test'
                        ? 'Gửi yêu cầu kiểm tra'
                        : widget.mode == 'create-provider'
                        ? 'Lưu kết nối'
                        : 'Xác nhận',
                    primary: true,
                    onPressed:
                        command.busy ||
                            !serverReady ||
                            widget.mode == 'build' && preview == null
                        ? null
                        : submit,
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
                  title: 'Tập tài liệu đã xem trước',
                ),
                AiMeta('SHA-256', '${p['corpus_sha256']}'),
                AiMeta('Tổng số đoạn tài liệu', '${p['expected_count']}'),
                AiMeta(
                  'Số đoạn dùng lại / cần xử lý',
                  '${p['copy_count']} / ${p['embed_count']}',
                ),
                AiMeta(
                  'Số lần dự kiến gọi dịch vụ AI',
                  '${p['planned_calls']}',
                ),
              ],
            ),
          ),
      ],
    );
  }
}
