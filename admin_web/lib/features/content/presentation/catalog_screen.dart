import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/admin_widgets.dart';
import '../../../core/theme/admin_theme.dart';
import '../content_providers.dart';
import '../domain/content_models.dart';
import 'content_commands.dart';

class CatalogScreen extends ConsumerStatefulWidget {
  const CatalogScreen({super.key, required this.kind});
  final CatalogKind kind;
  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends ConsumerState<CatalogScreen> {
  String query = '';
  bool activeOnly = false;
  @override
  Widget build(BuildContext context) {
    final skills = widget.kind == CatalogKind.skill;
    final path = skills ? '/skills' : '/technologies';
    final data = ref.watch(catalogProvider(widget.kind));
    return AdminPage(
      eyebrow: 'ITERPREP · DANH MỤC',
      title: skills ? 'Kỹ năng' : 'Công nghệ',
      subtitle: 'Danh mục dùng trong khung năng lực. Nội dung đã công bố được giữ nguyên để bảo toàn lịch sử.',
      actions: [
        AdminButton(
          skills ? 'Thêm kỹ năng' : 'Thêm công nghệ',
          onPressed: () => context.go('$path/new'),
        ),
        AdminButton(
          'Tải lại',
          secondary: true,
          onPressed: () => ref.invalidate(catalogProvider(widget.kind)),
        ),
      ],
      children: [
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Tìm theo tên hoặc mã'),
              const SizedBox(height: 8),
              CupertinoTextField(
                placeholder: 'Nhập để tìm',
                padding: const EdgeInsets.all(14),
                decoration: adminFieldDecoration(context),
                style: AdminTypography.body(context),
                placeholderStyle: AdminTypography.body(context).copyWith(
                  color: AdminColors.resolve(context, AdminColors.disabledInk),
                ),
                onChanged: (value) =>
                    setState(() => query = value.toLowerCase()),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(child: Text('Chỉ đang hoạt động')),
                  CupertinoSwitch(
                    value: activeOnly,
                    onChanged: (v) => setState(() => activeOnly = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        ...data.when(
          loading: () => [const Text('Đang tải danh mục…')],
          error: (e, _) => [
            FeedbackPanel(
              errorMessage(e),
              onRetry: () => ref.invalidate(catalogProvider(widget.kind)),
            ),
          ],
          data: (items) {
            final filtered = items
                .where(
                  (i) =>
                      (!activeOnly || i.active) &&
                      '${i.name} ${i.code}'.toLowerCase().contains(query),
                )
                .toList();
            if (filtered.isEmpty) {
              return [
                FeedbackPanel(
                  items.isEmpty
                      ? 'Chưa có nội dung. Thêm mục đầu tiên để chuẩn bị khung năng lực.'
                      : 'Không tìm thấy nội dung phù hợp.',
                ),
              ];
            }
            return [
              for (final item in filtered)
                Paper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(item.code, style: AdminTypography.caption(context)),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: AdminStatusBadge(
                          item.active ? 'Đang hoạt động' : 'Đã ngừng hoạt động',
                          tone: item.active
                              ? AdminStatusTone.success
                              : AdminStatusTone.neutral,
                        ),
                      ),
                      if (item.description != null) ...[
                        const SizedBox(height: 8),
                        Text(item.description!),
                      ],
                      const SizedBox(height: 16),
                      AdminButton(
                        'Chỉnh sửa',
                        secondary: true,
                        onPressed: () => context.go('$path/${item.id}'),
                      ),
                    ],
                  ),
                ),
            ];
          },
        ),
      ],
    );
  }
}

class CatalogEditorScreen extends ConsumerWidget {
  const CatalogEditorScreen({super.key, required this.kind, this.id});
  final CatalogKind kind;
  final String? id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(catalogProvider(kind));
    if (id == null) return _CatalogForm(kind: kind);
    return data.when(
      loading: () =>
          const AdminPage(title: 'Danh mục', children: [Text('Đang tải…')]),
      error: (e, _) => AdminPage(
        title: 'Danh mục',
        children: [
          FeedbackPanel(
            errorMessage(e),
            onRetry: () => ref.invalidate(catalogProvider(kind)),
          ),
        ],
      ),
      data: (items) {
        final item = items.where((i) => i.id == id).firstOrNull;
        return item == null
            ? const AdminPage(
                title: 'Không tìm thấy nội dung.',
                children: [Text('Nội dung này không còn trong danh mục.')],
              )
            : _CatalogForm(
                key: ValueKey('${kind.name}:$id'),
                kind: kind,
                item: item,
              );
      },
    );
  }
}

class _CatalogForm extends ConsumerStatefulWidget {
  const _CatalogForm({super.key, required this.kind, this.item});
  final CatalogKind kind;
  final CatalogItem? item;
  @override
  ConsumerState<_CatalogForm> createState() => _CatalogFormState();
}

class _CatalogFormState extends ConsumerState<_CatalogForm> {
  late final code = TextEditingController(text: widget.item?.code);
  late final name = TextEditingController(text: widget.item?.name);
  late final description = TextEditingController(
    text: widget.item?.description,
  );
  late final misconceptions = TextEditingController(
    text: widget.item?.misconceptions.join('\n'),
  );
  late bool active = widget.item?.active ?? true;
  String? validation;
  @override
  void dispose() {
    for (final c in [code, name, description, misconceptions]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skill = widget.kind == CatalogKind.skill;
    final action = ref.watch(contentCommandsProvider);
    return AdminPage(
      title:
          '${widget.item == null ? 'Thêm' : 'Sửa'} ${skill ? 'kỹ năng' : 'công nghệ'}',
      children: [
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabeledField(
                'Mã',
                controller: code,
                enabled: widget.item == null && !action.busy,
                maxLength: 64,
                placeholder: 'vi_du_ma',
              ),
              LabeledField(
                'Tên',
                controller: name,
                enabled: !action.busy,
                maxLength: 160,
              ),
              if (skill) ...[
                LabeledField(
                  'Mô tả',
                  controller: description,
                  enabled: !action.busy,
                  maxLines: 4,
                  maxLength: 4000,
                ),
                LabeledField(
                  'Hiểu nhầm thường gặp · mỗi dòng một nội dung',
                  controller: misconceptions,
                  enabled: !action.busy,
                  maxLines: 5,
                ),
              ],
              if (widget.item != null)
                Row(
                  children: [
                    const Expanded(child: Text('Đang hoạt động')),
                    CupertinoSwitch(
                      value: active,
                      onChanged: action.busy
                          ? null
                          : (v) => setState(() => active = v),
                    ),
                  ],
                ),
              if (validation ?? action.error case final error?) ...[
                const SizedBox(height: 16),
                FeedbackPanel(error),
              ],
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  AdminButton(
                    'Lưu thay đổi',
                    busy: action.busy,
                    onPressed: _save,
                  ),
                  AdminButton(
                    'Về danh sách',
                    secondary: true,
                    onPressed: action.busy
                        ? null
                        : () => context.go(skill ? '/skills' : '/technologies'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _save() async {
    final codes = code.text.trim(), names = name.text.trim();
    final notes = misconceptions.text
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    String? error;
    if (!RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(codes)) {
      error =
          'Mã phải bắt đầu bằng chữ thường, chỉ gồm chữ, số và dấu gạch dưới.';
    } else if (names.isEmpty ||
        names.runes.length > 160 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(names)) {
      error = 'Tên cần từ 1–160 ký tự, nằm trên một dòng.';
    } else if (description.text.runes.length > 4000 ||
        notes.length > 50 ||
        notes.any((s) => s.runes.length > 500)) {
      error = 'Mô tả tối đa 4.000 ký tự; tối đa 50 hiểu nhầm, mỗi dòng tối đa 500 ký tự.';
    }
    setState(() => validation = error);
    if (error != null) return;
    final result = await ref
        .read(contentCommandsProvider.notifier)
        .saveCatalog(
          widget.kind,
          id: widget.item?.id,
          code: codes,
          name: names,
          description: description.text.trim().isEmpty
              ? null
              : description.text.trim(),
          misconceptions: notes,
          active: active,
        );
    if (result != null && mounted) {
      context.go(
        widget.kind == CatalogKind.skill ? '/skills' : '/technologies',
      );
    }
  }
}
