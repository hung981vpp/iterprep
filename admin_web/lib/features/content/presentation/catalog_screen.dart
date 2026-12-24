import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../../shared/widgets/admin_list_page.dart';
import '../../../shared/widgets/admin_empty_state.dart';
import '../content_providers.dart';
import '../../auth/auth_providers.dart';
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
  final _search = TextEditingController();

  void clearFilters() {
    _search.clear();
    setState(() {
      query = '';
      activeOnly = false;
    });
  }

  Widget emptyState(bool noData) => AdminEmptyState(
    title: noData ? 'Chưa có nội dung.' : 'Không tìm thấy nội dung phù hợp',
    description: noData
        ? 'Thêm mục đầu tiên để chuẩn bị khung năng lực.'
        : 'Thử đổi từ khóa hoặc xóa bộ lọc để xem lại danh sách.',
    actionLabel: noData ? null : 'Xóa bộ lọc',
    onAction: noData ? null : clearFilters,
  );

  void _details(CatalogItem item) {
    final origin = ref.read(contentRepositoryProvider);
    final session = ref.read(adminSessionProvider);
    final reduced = AdminMotion.resolve(context) == Duration.zero;
    showShadSheet<void>(
      context: context,
      side: ShadSheetSide.right,
      animateIn: reduced ? const [] : null,
      animateOut: reduced ? const [] : null,
      builder: (_) => Consumer(
        builder: (context, modalRef, _) {
          final valid =
              identical(origin, modalRef.watch(contentRepositoryProvider)) &&
              identical(session, modalRef.watch(adminSessionProvider));
          return ShadSheet(
            constraints: BoxConstraints(
              maxWidth: (MediaQuery.sizeOf(context).width * .5).clamp(0, 640),
            ),
            title: Text(valid ? item.name : 'Phiên đã thay đổi'),
            actions: [
              AdminButton(
                'Đóng',
                secondary: true,
                onPressed: () => Navigator.pop(context),
              ),
            ],
            child: SizedBox(
              width: 520,
              child: valid
                  ? ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * .75,
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AdminStatusBadge(
                              item.active ? 'Đang hoạt động' : 'Ngừng sử dụng',
                              tone: item.active
                                  ? AdminStatusTone.success
                                  : AdminStatusTone.neutral,
                            ),
                            const SizedBox(height: AdminSpacing.lg),
                            AdminMetaRow(label: 'Mã', value: item.code),
                            AdminMetaRow(label: 'Mã định danh', value: item.id),
                            const SizedBox(height: AdminSpacing.md),
                            Text(
                              'Mô tả',
                              style: AdminTypography.bodyStrong(context),
                            ),
                            const SizedBox(height: AdminSpacing.sm),
                            Text(item.description ?? 'Chưa có mô tả'),
                            if (item.misconceptions.isNotEmpty) ...[
                              const SizedBox(height: AdminSpacing.md),
                              Text(
                                'Hiểu nhầm thường gặp',
                                style: AdminTypography.bodyStrong(context),
                              ),
                              for (final text in item.misconceptions)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text('• $text'),
                                ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : const Text(
                      'Đóng cửa sổ và tải lại dữ liệu của tài khoản hiện tại.',
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget _rowMenu(CatalogItem item) {
    final origin = ref.read(contentRepositoryProvider);
    final session = ref.read(adminSessionProvider);
    bool current() =>
        mounted &&
        identical(origin, ref.read(contentRepositoryProvider)) &&
        identical(session, ref.read(adminSessionProvider));
    return KiteMenu(
      trigger: (context, open) => KiteTooltip(
        message: 'Thao tác danh mục',
        child: ShadIconButton.ghost(
          key: ValueKey('catalog-actions-${item.id}'),
          icon: const Icon(LucideIcons.ellipsis, size: 16),
          onPressed: open,
        ),
      ),
      items: [
        KiteMenuItem(
          label: 'Xem chi tiết',
          icon: LucideIcons.eye,
          onPressed: () {
            if (current()) _details(item);
          },
        ),
        KiteMenuItem(
          label: 'Chỉnh sửa',
          icon: LucideIcons.pencil,
          onPressed: () {
            if (current()) {
              context.go(
                '${widget.kind == CatalogKind.skill ? '/skills' : '/technologies'}/${item.id}',
              );
            }
          },
        ),
      ],
    );
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skills = widget.kind == CatalogKind.skill;
    final path = skills ? '/skills' : '/technologies';
    final data = ref.watch(catalogProvider(widget.kind));
    final statusFilter = AdminDropdown(
      'Trạng thái: ${activeOnly ? 'Đang hoạt động' : 'Tất cả'}',
      value: activeOnly ? 'ACTIVE' : '',
      choices: const {'': 'Tất cả', 'ACTIVE': 'Đang hoạt động'},
      leading: const Icon(LucideIcons.listFilter, size: 14),
      onChanged: (v) => setState(() => activeOnly = v == 'ACTIVE'),
    );
    final actions = <Widget>[
      if (query.isNotEmpty || activeOnly)
        AdminButton(
          'Xóa bộ lọc',
          secondary: true,
          leading: const Icon(LucideIcons.filterX, size: 14),
          onPressed: clearFilters,
        ),
      AdminButton(
        skills ? 'Thêm kỹ năng' : 'Thêm công nghệ',
        leading: const Icon(LucideIcons.plus, size: 15),
        onPressed: () => context.go('$path/new'),
      ),
      AdminButton(
        'Tải lại',
        secondary: true,
        leading: const Icon(LucideIcons.refreshCw, size: 15),
        onPressed: () => ref.invalidate(catalogProvider(widget.kind)),
      ),
    ];
    if (useAdminListTable(context)) {
      List<CatalogItem> filtered(List<CatalogItem> items) => items
          .where(
            (i) =>
                (!activeOnly || i.active) &&
                '${i.name} ${i.code}'.toLowerCase().contains(query),
          )
          .toList();
      return AdminListPage(
        description: skills
            ? 'Kỹ năng dùng trong khung năng lực và câu hỏi.'
            : 'Công nghệ dùng để phân loại khung, câu hỏi và tài liệu.',
        helpTitle: skills ? 'Hướng dẫn kỹ năng' : 'Hướng dẫn công nghệ',
        helpSteps: [
          'Tìm theo tên hoặc mã, lọc trạng thái nếu cần.',
          skills
              ? 'Chọn Thêm kỹ năng để tạo; dùng menu ⋯ để xem hoặc sửa.'
              : 'Chọn Thêm công nghệ để tạo; dùng menu ⋯ để xem hoặc sửa.',
        ],
        helpNotes: const [
          'Tắt Đang hoạt động để ngừng dùng. Không xóa hoặc tự sửa bản đã công bố.',
        ],
        toolbar: [
          SizedBox(
            width: 280,
            child: KiteInput(
              controller: _search,
              semanticLabel: 'Tìm theo tên hoặc mã',
              placeholder: 'Tìm theo tên hoặc mã…',
              leading: const Icon(LucideIcons.search, size: 16),
              onChanged: (v) => setState(() => query = v.toLowerCase()),
            ),
          ),
          statusFilter,
          ...actions,
        ],
        footer: data.asData == null
            ? null
            : Text(
                '${filtered(data.asData!.value).length} ${skills ? 'kỹ năng' : 'công nghệ'}',
                style: KiteText.of(context).muted,
              ),
        child: data.when(
          loading: () => const AdminSkeleton.table(label: 'Đang tải danh mục…'),
          error: (e, _) => FeedbackPanel(
            errorMessage(e),
            tone: AdminNoticeTone.error,
            onRetry: () => ref.invalidate(catalogProvider(widget.kind)),
          ),
          data: (items) {
            final rows = filtered(items);
            if (rows.isEmpty) {
              return emptyState(items.isEmpty);
            }
            return KiteDataTable(
              key: ValueKey(
                Object.hashAll(
                  rows.map(
                    (r) => (
                      r.id,
                      r.code,
                      r.name,
                      r.description,
                      r.active,
                      Object.hashAll(r.misconceptions),
                    ),
                  ),
                ),
              ),
              paginate: false,
              rowActionTitle: 'Thao tác',
              rowActionBuilder: (index) => _rowMenu(rows[index]),
              columns: [
                for (final column in const {
                  'name': 'Tên',
                  'code': 'Mã',
                  'description': 'Mô tả',
                  'status': 'Trạng thái',
                }.entries)
                  TrinaColumn(
                    title: column.value,
                    field: column.key,
                    width: column.key == 'description' ? 400 : 220,
                    type: TrinaColumnType.text(),
                    readOnly: true,
                    enableSorting: false,
                    enableColumnDrag: false,
                    enableContextMenu: false,
                  ),
              ],
              rows: [
                for (final item in rows)
                  TrinaRow(
                    cells: {
                      'name': TrinaCell(value: item.name),
                      'code': TrinaCell(value: item.code),
                      'description': TrinaCell(
                        value: item.description ?? 'Chưa có mô tả',
                      ),
                      'status': TrinaCell(
                        value: item.active ? 'Đang hoạt động' : 'Ngừng sử dụng',
                      ),
                    },
                  ),
              ],
              rowActionIcon: LucideIcons.pencil,
              rowActionTooltip: 'Chỉnh sửa',
              onRowTap: (i) => context.go('$path/${rows[i].id}'),
            );
          },
        ),
      );
    }
    return AdminPage(
      eyebrow: 'CHUYÊN GIA NỘI DUNG · DANH MỤC',
      title: skills ? 'Kỹ năng' : 'Công nghệ',
      subtitle: 'Danh mục dùng trong khung năng lực. Nội dung đã công bố được giữ nguyên để bảo toàn lịch sử.',
      actions: actions,
      children: [
        Paper(
          padding: const EdgeInsets.all(AdminSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabeledField(
                'Tìm theo tên hoặc mã',
                controller: _search,
                placeholder: 'Nhập để tìm',
                leading: Icon(
                  LucideIcons.search,
                  size: 16,
                  color: AdminColors.resolve(context, AdminColors.muted),
                ),
                onChanged: (value) =>
                    setState(() => query = value.toLowerCase()),
              ),
              statusFilter,
            ],
          ),
        ),
        ...data.when(
          loading: () => [
            const AdminSkeleton.cards(label: 'Đang tải danh mục…'),
          ],
          error: (e, _) => [
            FeedbackPanel(
              errorMessage(e),
              tone: AdminNoticeTone.error,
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
              return [emptyState(items.isEmpty)];
            }
            return [
              for (final item in filtered)
                Paper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AdminSpacing.sm,
                        runSpacing: AdminSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _rowMenu(item),
                          Text(
                            item.name,
                            style: AdminTypography.cardTitle(context),
                          ),
                          AdminStatusBadge(
                            item.active
                                ? 'Đang hoạt động'
                                : 'Đã ngừng hoạt động',
                            tone: item.active
                                ? AdminStatusTone.success
                                : AdminStatusTone.neutral,
                          ),
                        ],
                      ),
                      const SizedBox(height: AdminSpacing.xs),
                      Text(
                        item.code,
                        style: AdminTypography.code(context).copyWith(
                          fontSize: 12.5,
                          color: AdminColors.resolve(
                            context,
                            AdminColors.muted,
                          ),
                        ),
                      ),
                      if (item.description != null) ...[
                        const SizedBox(height: AdminSpacing.md),
                        Text(
                          item.description!,
                          style: AdminTypography.body(context),
                        ),
                      ],
                      const SizedBox(height: AdminSpacing.md),
                      AdminButton(
                        'Chỉnh sửa',
                        secondary: true,
                        compact: true,
                        leading: const Icon(LucideIcons.pencil, size: 14),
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
      loading: () => const AdminPage(
        eyebrow: 'CHUYÊN GIA NỘI DUNG · DANH MỤC',
        title: 'Danh mục',
        children: [AdminSkeleton(label: 'Đang tải…')],
      ),
      error: (e, _) => AdminPage(
        eyebrow: 'CHUYÊN GIA NỘI DUNG · DANH MỤC',
        title: 'Danh mục',
        children: [
          FeedbackPanel(
            errorMessage(e),
            tone: AdminNoticeTone.error,
            onRetry: () => ref.invalidate(catalogProvider(kind)),
          ),
        ],
      ),
      data: (items) {
        final item = items.where((i) => i.id == id).firstOrNull;
        return item == null
            ? const AdminPage(
                eyebrow: 'CHUYÊN GIA NỘI DUNG · DANH MỤC',
                title: 'Không tìm thấy nội dung.',
                children: [
                  FeedbackPanel(
                    'Nội dung này không còn trong danh mục.',
                    tone: AdminNoticeTone.warning,
                  ),
                ],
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
    return AdminEditorPage(
      icon: skill ? LucideIcons.graduationCap : LucideIcons.code,
      summary: skill
          ? 'Kỹ năng được dùng để xây dựng khung năng lực và phân loại câu hỏi.'
          : 'Công nghệ giúp người học tìm đúng mục tiêu và nội dung phù hợp.',
      notes: [
        'Tên là nội dung hiển thị trên app. Viết ngắn gọn, dễ nhận biết.',
        widget.item == null
            ? 'Mã dùng chữ thường, số và dấu gạch dưới. Sau khi tạo không thể đổi mã.'
            : 'Mã được giữ nguyên để bảo toàn các liên kết đã có.',
      ],
      preview: ValueListenableBuilder<TextEditingValue>(
        valueListenable: name,
        builder: (context, value, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tên hiển thị', style: KiteText.of(context).muted),
            const SizedBox(height: KiteSpace.sm),
            Text(
              value.text.trim().isEmpty ? 'Chưa nhập tên' : value.text.trim(),
              style: KiteText.of(context).large,
            ),
          ],
        ),
      ),
      subtitle: skill
          ? 'Mô tả kỹ năng và những hiểu nhầm cần nhận diện.'
          : 'Đặt tên, mã và mô tả ngắn về công nghệ.',
      title:
          '${widget.item == null ? 'Thêm' : 'Sửa'} ${skill ? 'kỹ năng' : 'công nghệ'}',
      actions: [
        AdminButton(
          'Về danh sách',
          secondary: true,
          leading: const Icon(LucideIcons.arrowLeft, size: 15),
          onPressed: action.busy
              ? null
              : () => context.go(skill ? '/skills' : '/technologies'),
        ),
      ],
      children: [
        Paper(
          title: Text(skill ? 'Thông tin kỹ năng' : 'Thông tin công nghệ'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminFormGrid(
                children: [
                  LabeledField(
                    'Mã',
                    controller: code,
                    enabled: widget.item == null && !action.busy,
                    maxLength: 64,
                    placeholder: skill ? 'vd: python_core' : 'vd: python',
                    helper: widget.item == null
                        ? 'Không thể đổi mã sau khi tạo.'
                        : 'Mã không thể chỉnh sửa.',
                  ),
                  LabeledField(
                    'Tên',
                    controller: name,
                    enabled: !action.busy,
                    maxLength: 160,
                    placeholder: skill ? 'vd: Lập trình Python' : 'vd: Python',
                  ),
                ],
              ),
              LabeledField(
                'Mô tả',
                controller: description,
                enabled: !action.busy,
                maxLines: 4,
                maxLength: 4000,
                placeholder: skill
                    ? 'Kỹ năng này giúp người học làm được gì?'
                    : 'Công nghệ này là gì và thường dùng để làm gì?',
                helper: 'Không bắt buộc · tối đa 4.000 ký tự.',
              ),
              if (skill) ...[
                LabeledField(
                  'Hiểu nhầm thường gặp · mỗi dòng một nội dung',
                  controller: misconceptions,
                  enabled: !action.busy,
                  maxLines: 5,
                ),
              ],
              if (widget.item != null)
                AdminSwitch(
                  label: 'Đang hoạt động',
                  value: active,
                  onChanged: action.busy
                      ? null
                      : (v) => setState(() => active = v),
                ),
              if (validation ?? action.error case final error?) ...[
                const SizedBox(height: AdminSpacing.md),
                AdminToastNotice(error, tone: AdminNoticeTone.error),
              ],
              const SizedBox(height: AdminSpacing.lg),
              AdminEditorActions(
                children: [
                  AdminButton(
                    'Hủy',
                    secondary: true,
                    onPressed: action.busy
                        ? null
                        : () => context.go(skill ? '/skills' : '/technologies'),
                  ),
                  AdminButton(
                    'Lưu thay đổi',
                    busy: action.busy,
                    leading: const Icon(LucideIcons.save, size: 15),
                    onPressed: _save,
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
