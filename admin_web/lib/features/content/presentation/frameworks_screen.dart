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
import 'content_commands.dart';
import '../domain/content_models.dart';

class FrameworksScreen extends ConsumerStatefulWidget {
  const FrameworksScreen({super.key});
  @override
  ConsumerState<FrameworksScreen> createState() => _FrameworksScreenState();
}

class _FrameworksScreenState extends ConsumerState<FrameworksScreen> {
  String status = 'ALL', query = '';
  final _search = TextEditingController();

  void clearFilters() {
    _search.clear();
    setState(() {
      status = 'ALL';
      query = '';
    });
  }

  Widget _rowMenu(ContentFramework frame) {
    final origin = ref.read(contentRepositoryProvider);
    final session = ref.read(adminSessionProvider);
    final command = ref.read(contentCommandsProvider);
    bool current() =>
        mounted &&
        identical(origin, ref.read(contentRepositoryProvider)) &&
        identical(session, ref.read(adminSessionProvider)) &&
        !ref.read(contentCommandsProvider).busy;
    return KiteMenu(
      trigger: (context, open) => KiteTooltip(
        message: 'Thao tác khung',
        child: ShadIconButton.ghost(
          key: ValueKey('framework-actions-${frame.id}'),
          enabled: !command.busy,
          icon: const Icon(LucideIcons.ellipsis, size: 16),
          onPressed: open,
        ),
      ),
      items: [
        KiteMenuItem(
          label: 'Xem chi tiết',
          icon: LucideIcons.eye,
          onPressed: () {
            if (current()) context.go('/frameworks/${frame.id}');
          },
        ),
        if (frame.draft) ...[
          KiteMenuItem(
            label: 'Chỉnh sửa bản nháp',
            icon: LucideIcons.pencil,
            onPressed: () {
              if (current()) context.go('/frameworks/${frame.id}');
            },
          ),
          const KiteMenuItem.separator(),
          KiteMenuItem(
            label: 'Xóa bản nháp',
            icon: LucideIcons.trash2,
            destructive: true,
            onPressed: () async {
              if (!current()) return;
              final accepted = await confirmAction(
                context,
                'Xóa bản nháp?',
                'Thao tác này xóa bản nháp cùng các kỹ năng đã gắn.',
                confirmLabel: 'Xóa bản nháp',
                icon: LucideIcons.trash2,
              );
              if (!accepted || !current()) return;
              final deleted = await ref
                  .read(contentCommandsProvider.notifier)
                  .delete(frame);
              if (deleted &&
                  mounted &&
                  identical(origin, ref.read(contentRepositoryProvider))) {
                KiteToast.show(
                  context,
                  title: 'Đã xóa bản nháp',
                  tone: KiteTone.success,
                );
              }
            },
          ),
        ],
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
    final data = ref.watch(frameworksProvider);
    final command = ref.watch(contentCommandsProvider);
    final actions = <Widget>[
      if (status != 'ALL' || query.isNotEmpty)
        AdminButton(
          'Xóa bộ lọc',
          secondary: true,
          leading: const Icon(LucideIcons.filterX, size: 14),
          onPressed: clearFilters,
        ),
      AdminButton(
        'Tạo bản nháp',
        leading: const Icon(LucideIcons.plus, size: 15),
        onPressed: () => context.go('/frameworks/new'),
      ),
      AdminButton(
        'Tải lại',
        secondary: true,
        leading: const Icon(LucideIcons.refreshCw, size: 15),
        onPressed: () => ref.invalidate(frameworksProvider),
      ),
    ];
    final statusFilter = AdminDropdown(
      'Trạng thái: ${statusLabels[status] ?? 'Tất cả'}',
      value: status,
      choices: {'ALL': 'Tất cả', ...statusLabels},
      leading: const Icon(LucideIcons.listFilter, size: 14),
      onChanged: (v) => setState(() => status = v),
    );
    if (useAdminListTable(context)) {
      return AdminListPage(
        header: [
          if (command.error != null)
            AdminToastNotice(command.error!, tone: AdminNoticeTone.error),
        ],
        description: 'Khung năng lực xác định các kỹ năng và mức cần đạt cho từng mục tiêu nghề nghiệp.',
        helpTitle: 'Hướng dẫn khung năng lực',
        helpSteps: const [
          'Tìm theo vị trí hoặc công nghệ, rồi chọn trạng thái để thu hẹp danh sách.',
          'Chọn Tạo bản nháp, xác định vị trí, cấp độ, công nghệ và thêm các kỹ năng cần đánh giá.',
          'Mở khung để nhập trọng số, mức năng lực cần đạt, kiểm tra và công bố bằng tài khoản chuyên gia.',
        ],
        helpNotes: const [
          'Khung đã công bố không sửa trực tiếp. Hãy sao chép để tạo phiên bản mới.',
          'Chỉ xóa được bản nháp. Ngừng sử dụng khung vẫn giữ mục tiêu và lịch sử đã có.',
          'Công bố khung chưa có nghĩa là ngân hàng câu hỏi đã đủ điều kiện mở đánh giá.',
        ],
        toolbar: [
          SizedBox(
            width: 280,
            child: KiteInput(
              controller: _search,
              semanticLabel: 'Tìm vị trí hoặc công nghệ',
              placeholder: 'Tìm khung năng lực…',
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
                '${_filtered(data.asData!.value).length} khung năng lực',
                style: KiteText.of(context).muted,
              ),
        child: data.when(
          loading: () =>
              const AdminSkeleton.table(label: 'Đang tải khung năng lực…'),
          error: (e, _) => FeedbackPanel(
            errorMessage(e),
            tone: AdminNoticeTone.error,
            onRetry: () => ref.invalidate(frameworksProvider),
          ),
          data: (items) => _filtered(items).isEmpty
              ? _emptyState(context, items.isEmpty)
              : _table(context, _filtered(items)),
        ),
      );
    }
    return AdminPage(
      eyebrow: 'CHUYÊN GIA NỘI DUNG · KHUNG NĂNG LỰC',
      title: 'Khung năng lực',
      subtitle: 'Bản nháp → chuyên gia duyệt → công bố. Các phiên bản đã công bố được giữ nguyên.',
      actions: actions,
      children: [
        if (command.error != null)
          AdminToastNotice(command.error!, tone: AdminNoticeTone.error),
        Paper(
          padding: const EdgeInsets.all(AdminSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabeledField(
                'Tìm vị trí hoặc công nghệ',
                controller: _search,
                placeholder: 'Nhập để tìm',
                leading: Icon(
                  LucideIcons.search,
                  size: 16,
                  color: AdminColors.resolve(context, AdminColors.muted),
                ),
                onChanged: (v) => setState(() => query = v.toLowerCase()),
              ),
              Align(alignment: Alignment.centerLeft, child: statusFilter),
            ],
          ),
        ),
        ...data.when(
          loading: () => [
            const AdminSkeleton.cards(label: 'Đang tải khung năng lực…'),
          ],
          error: (e, _) => [
            FeedbackPanel(
              errorMessage(e),
              tone: AdminNoticeTone.error,
              onRetry: () => ref.invalidate(frameworksProvider),
            ),
          ],
          data: (items) {
            final filtered = _filtered(items);
            if (filtered.isEmpty) {
              return [_emptyState(context, items.isEmpty)];
            }
            return [
              for (final f in filtered)
                Paper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AdminSpacing.sm,
                        runSpacing: AdminSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _rowMenu(f),
                          Text(
                            f.role,
                            style: AdminTypography.cardTitle(context)
                                .copyWith(fontSize: 18),
                          ),
                          AdminStatusBadge(
                            statusLabels[f.status] ?? f.status,
                            tone: switch (f.status) {
                              'PUBLISHED' => AdminStatusTone.success,
                              'DRAFT' => AdminStatusTone.accent,
                              _ => AdminStatusTone.neutral,
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: AdminSpacing.xs),
                      Text(
                        '${levelLabels[f.level]} · ${f.technologyName} · Phiên bản ${f.version}',
                        style: AdminTypography.body(context),
                      ),
                      const SizedBox(height: AdminSpacing.md),
                      Wrap(
                        spacing: AdminSpacing.md,
                        runSpacing: AdminSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${f.skills.length} kỹ năng · Lần sửa ${f.revision}',
                            style: AdminTypography.caption(context),
                          ),
                          AdminButton(
                            'Mở khung',
                            secondary: true,
                            compact: true,
                            leading: const Icon(LucideIcons.eye, size: 14),
                            onPressed: () => context.go('/frameworks/${f.id}'),
                          ),
                        ],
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

  Widget _emptyState(BuildContext context, bool noData) => AdminEmptyState(
    title: noData ? 'Chưa có khung năng lực' : 'Không tìm thấy khung phù hợp',
    description: noData
        ? 'Tạo bản nháp đầu tiên từ danh mục và nội dung đã chuẩn bị.'
        : 'Thử đổi từ khóa hoặc xóa bộ lọc để xem thêm khung năng lực.',
    actionLabel: noData ? 'Tạo bản nháp' : 'Xóa bộ lọc',
    onAction: noData ? () => context.go('/frameworks/new') : clearFilters,
  );

  List<ContentFramework> _filtered(List<ContentFramework> items) => items
      .where(
        (f) =>
            (status == 'ALL' || f.status == status) &&
            '${f.role} ${f.technologyName}'.toLowerCase().contains(query),
      )
      .toList();
  Widget _table(BuildContext context, List<ContentFramework> filtered) =>
      KiteDataTable(
        key: ValueKey(filtered.map((f) => '${f.id}:${f.revision}').join('|')),
        paginate: false,
        columns: [
          for (final entry in const {
            'role': 'Vị trí',
            'technology': 'Công nghệ',
            'level': 'Cấp độ',
            'version': 'Phiên bản',
            'skills': 'Kỹ năng',
            'status': 'Trạng thái',
          }.entries)
            TrinaColumn(
              title: entry.value,
              field: entry.key,
              type: TrinaColumnType.text(),
              readOnly: true,
              enableSorting: false,
              enableColumnDrag: false,
              enableContextMenu: false,
            ),
          TrinaColumn(
            title: '',
            field: '_menu',
            width: 64,
            minWidth: 64,
            type: TrinaColumnType.text(),
            readOnly: true,
            enableSorting: false,
            enableColumnDrag: false,
            enableContextMenu: false,
            enableDropToResize: false,
            renderer: (cell) => Center(child: _rowMenu(filtered[cell.rowIdx])),
          ),
        ],
        rows: [
          for (final f in filtered)
            TrinaRow(
              cells: {
                '_menu': TrinaCell(value: ''),
                'role': TrinaCell(value: f.role),
                'technology': TrinaCell(value: f.technologyName),
                'level': TrinaCell(value: levelLabels[f.level] ?? f.level),
                'version': TrinaCell(value: 'v${f.version} · r${f.revision}'),
                'skills': TrinaCell(value: '${f.skills.length}'),
                'status': TrinaCell(value: statusLabels[f.status] ?? f.status),
              },
            ),
        ],
        rowActionIcon: LucideIcons.eye,
        rowActionTooltip: 'Mở khung',
        onRowTap: (index) => context.go('/frameworks/${filtered[index].id}'),
      );
}
