import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../../shared/widgets/admin_list_page.dart';
import '../content_providers.dart';
import '../domain/content_models.dart';

class FrameworksScreen extends ConsumerStatefulWidget {
  const FrameworksScreen({super.key});
  @override
  ConsumerState<FrameworksScreen> createState() => _FrameworksScreenState();
}

class _FrameworksScreenState extends ConsumerState<FrameworksScreen> {
  String status = 'ALL', query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(frameworksProvider);
    final actions = <Widget>[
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
    final statusFilter = AdminButton(
      'Trạng thái: ${statusLabels[status] ?? 'Tất cả'}',
      secondary: true,
      compact: true,
      leading: const Icon(LucideIcons.listFilter, size: 14),
      onPressed: () async {
        final v = await chooseValue(context, 'Lọc trạng thái', {
          'ALL': 'Tất cả',
          ...statusLabels,
        });
        if (v != null && mounted) setState(() => status = v);
      },
    );
    if (useAdminListTable(context)) {
      return AdminListPage(
        description: 'Bản nháp → chuyên gia duyệt → công bố. Giữ nguyên phiên bản đã công bố.',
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
          loading: () => const FeedbackPanel('Đang tải khung năng lực…'),
          error: (e, _) => FeedbackPanel(
            errorMessage(e),
            tone: AdminNoticeTone.error,
            onRetry: () => ref.invalidate(frameworksProvider),
          ),
          data: (items) => _filtered(items).isEmpty
              ? FeedbackPanel(
                  items.isEmpty
                      ? 'Chưa có khung năng lực. Tạo bản nháp từ danh mục và nội dung đã chuẩn bị.'
                      : 'Không có khung phù hợp bộ lọc.',
                )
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
            Paper(
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AdminColors.resolve(context, AdminColors.primary),
                    ),
                  ),
                  const SizedBox(width: AdminSpacing.md),
                  Expanded(
                    child: Text(
                      'Đang tải khung năng lực…',
                      style: AdminTypography.body(context),
                    ),
                  ),
                ],
              ),
            ),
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
              return [
                FeedbackPanel(
                  items.isEmpty
                      ? 'Chưa có khung năng lực. Tạo bản nháp từ danh mục và nội dung đã chuẩn bị.'
                      : 'Không có khung phù hợp bộ lọc.',
                ),
              ];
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
                            leading: const Icon(
                              LucideIcons.arrowUpRight,
                              size: 14,
                            ),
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
        ],
        rows: [
          for (final f in filtered)
            TrinaRow(
              cells: {
                'role': TrinaCell(value: f.role),
                'technology': TrinaCell(value: f.technologyName),
                'level': TrinaCell(value: levelLabels[f.level] ?? f.level),
                'version': TrinaCell(value: 'v${f.version} · r${f.revision}'),
                'skills': TrinaCell(value: '${f.skills.length}'),
                'status': TrinaCell(value: statusLabels[f.status] ?? f.status),
              },
            ),
        ],
        rowActionTooltip: 'Mở khung',
        onRowTap: (index) => context.go('/frameworks/${filtered[index].id}'),
      );
}
