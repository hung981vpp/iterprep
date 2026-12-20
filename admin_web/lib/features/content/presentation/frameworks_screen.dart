import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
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
    return AdminPage(
      eyebrow: 'CHUYÊN GIA NỘI DUNG · KHUNG NĂNG LỰC',
      title: 'Khung năng lực',
      subtitle: 'Bản nháp → chuyên gia duyệt → công bố. Các phiên bản đã công bố được giữ nguyên.',
      actions: [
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
      ],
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
              Align(
                alignment: Alignment.centerLeft,
                child: AdminButton(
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
                ),
              ),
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
            final filtered = items
                .where(
                  (f) =>
                      (status == 'ALL' || f.status == status) &&
                      '${f.role} ${f.technologyName}'.toLowerCase().contains(
                        query,
                      ),
                )
                .toList();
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
              if (KiteBreak.isDesktop(context))
                Padding(
                  padding: const EdgeInsets.only(bottom: KiteSpace.lg),
                  child: SizedBox(
                    height: (filtered.length * 46.0 + 48).clamp(170, 550),
                    child: KiteDataTable(
                      key: ValueKey(
                        filtered.map((f) => '${f.id}:${f.revision}').join('|'),
                      ),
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
                              'level': TrinaCell(
                                value: levelLabels[f.level] ?? f.level,
                              ),
                              'version': TrinaCell(
                                value: 'v${f.version} · r${f.revision}',
                              ),
                              'skills': TrinaCell(value: '${f.skills.length}'),
                              'status': TrinaCell(
                                value: statusLabels[f.status] ?? f.status,
                              ),
                            },
                          ),
                      ],
                      rowActionTooltip: 'Mở khung',
                      onRowTap: (index) =>
                          context.go('/frameworks/${filtered[index].id}'),
                    ),
                  ),
                )
              else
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
                              onPressed: () =>
                                  context.go('/frameworks/${f.id}'),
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
}
