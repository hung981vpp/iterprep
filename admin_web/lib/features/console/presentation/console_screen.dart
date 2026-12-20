import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/account_provider.dart';
import '../../auth/auth_providers.dart';
import '../console_providers.dart';
import '../data/console_repository.dart';

const consoleTitles = {
  'overview': 'Tổng quan vận hành',
  'accounts': 'Tài khoản và quyền',
  'reports': 'Phản ánh câu hỏi',
  'sources': 'Nguồn tri thức',
  'audit': 'Nhật ký kiểm toán',
  'imports': 'Lịch sử nhập câu hỏi',
};

const _consoleSubtitles = {
  'overview': 'Số liệu tổng hợp đọc trực tiếp từ máy chủ; không ước lượng hoặc tự tính chi phí.',
  'accounts': 'Quản lý trạng thái hoạt động và phân tách vai trò learner, expert, admin.',
  'reports':
      'Xem xét và xử lý phản ánh của người học gắn với đúng phiên bản câu hỏi.',
  'sources':
      'Quản lý tài liệu Markdown, chỉ mục dẫn xuất và vòng đời nguồn tri thức.',
  'audit': 'Tra cứu lịch sử thao tác quản trị, người thực hiện, kết quả và mã lý do.',
  'imports': 'Theo dõi lịch sử nhập gói câu hỏi từ công cụ operator; không phải phê duyệt công bố.',
};

const _consoleEyebrows = {
  'overview': 'QUẢN TRỊ HỆ THỐNG · VẬN HÀNH',
  'accounts': 'QUẢN TRỊ HỆ THỐNG · PHÂN QUYỀN',
  'reports': 'CHUYÊN GIA NỘI DUNG · CHẤT LƯỢNG',
  'sources': 'CHUYÊN GIA NỘI DUNG · TRI THỨC',
  'audit': 'QUẢN TRỊ HỆ THỐNG · KIỂM TOÁN',
  'imports': 'QUẢN TRỊ HỆ THỐNG · NHẬP LIỆU',
};

const consoleFields = {
  'id': 'ID',
  'indexes': 'Chỉ mục dẫn xuất (ID / trạng thái / số đoạn)',
  'display_name': 'Tên hiển thị',
  'account_status': 'Trạng thái tài khoản',
  'roles': 'Quyền',
  'status': 'Trạng thái',
  'title': 'Tiêu đề',
  'version': 'Phiên bản',
  'checksum': 'SHA-256',
  'license_note': 'Ghi chú sử dụng',
  'chunk_count': 'Số đoạn legacy',
  'reason': 'Phản ánh',
  'resolution': 'Cách xử lý',
  'question_version_id': 'Phiên bản câu hỏi',
  'created_at': 'Thời điểm',
  'resolved_at': 'Xử lý lúc',
  'resolved_by': 'Chuyên gia',
  'exposure_at': 'Phát hành lúc',
  'action': 'Hành động',
  'entity_type': 'Loại đối tượng',
  'entity_id': 'Đối tượng',
  'actor_user_id': 'Người thực hiện',
  'outcome': 'Kết quả',
  'reason_code': 'Mã lý do',
  'package_name': 'Gói',
  'package_version': 'Phiên bản gói',
  'artifact_sha256': 'SHA-256 gói',
  'data_class': 'Nguồn gốc',
  'item_count': 'Số câu',
};

AdminStatusTone _statusTone(String? value) => switch (value?.toUpperCase()) {
  'ACTIVE' ||
  'READY' ||
  'RESOLVED' ||
  'SUCCESS' ||
  'ALLOWED' => AdminStatusTone.success,
  'PROCESSING' || 'IN_REVIEW' || 'OPEN' || 'DRAFT' => AdminStatusTone.info,
  'LOCKED' || 'RETIRED' || 'REJECTED' || 'DENIED' => AdminStatusTone.warning,
  'FAILED' || 'ERROR' => AdminStatusTone.error,
  _ => AdminStatusTone.neutral,
};

class ConsoleScreen extends ConsumerStatefulWidget {
  const ConsoleScreen({super.key, required this.section});
  final String section;
  @override
  ConsumerState<ConsoleScreen> createState() => _ConsoleState();
}

class _ConsoleState extends ConsumerState<ConsoleScreen> {
  String? after, status, search, error;
  bool busy = false;
  final cursors = <String?>[];
  final searchController = TextEditingController();

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  void reload() {
    ref.invalidate(consolePageProvider);
    ref.invalidate(consoleOverviewProvider);
  }

  Future<void> run(
    Future<Map<String, dynamic>> Function(ConsoleRepository) fn,
  ) async {
    if (busy) return;
    final repository = ref.read(consoleRepositoryProvider);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn(repository);
      if (!context.mounted ||
          !identical(repository, ref.read(consoleRepositoryProvider))) {
        return;
      }
      reload();
    } catch (e) {
      if (context.mounted &&
          identical(repository, ref.read(consoleRepositoryProvider))) {
        setState(() => error = errorMessage(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> command(
    Map<String, dynamic> row,
    String suffix,
    Map<String, dynamic> body,
    String warning,
  ) async {
    final origin = ref.read(consoleRepositoryProvider);
    final session = ref.read(adminSessionProvider);
    if (await confirmAction(context, 'Xác nhận thao tác', warning) != true ||
        !mounted) {
      return;
    }
    if (!identical(origin, ref.read(consoleRepositoryProvider)) ||
        !identical(session, ref.read(adminSessionProvider))) {
      return;
    }
    await run(
      (r) => r.command(
        'admin/console/${widget.section}/${row['id']}/$suffix',
        body,
      ),
    );
  }

  void _applySearch() {
    setState(() {
      search = searchController.text;
      after = null;
      cursors.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final allowed = ref.watch(consoleAllowedProvider(widget.section));
    final repository = ref.watch(consoleRepositoryProvider);
    final query = (
      section: widget.section,
      after: after,
      status: status,
      search: search,
    );
    final hasSearch = ['accounts', 'sources', 'audit'].contains(widget.section);
    final hasStatusFilter = [
      'accounts',
      'sources',
      'reports',
    ].contains(widget.section);
    return AdminPage(
      eyebrow: _consoleEyebrows[widget.section] ?? 'ITERPREP · QUẢN TRỊ',
      title: consoleTitles[widget.section]!,
      subtitle: _consoleSubtitles[widget.section],
      actions: [
        AdminButton(
          'Tải lại',
          secondary: true,
          leading: const Icon(LucideIcons.refreshCw, size: 15),
          onPressed: busy ? null : reload,
        ),
        if (widget.section == 'sources' && allowed)
          AdminButton(
            'Nhập nguồn có chỉ mục',
            leading: const Icon(LucideIcons.plus, size: 15),
            onPressed: () => context.go('/sources/new'),
          ),
        if (widget.section == 'sources')
          AdminButton(
            'Chỉ mục và reindex · Admin',
            secondary: true,
            leading: const Icon(LucideIcons.database, size: 15),
            onPressed: () => context.go('/settings/ai/indexes'),
          ),
        if (widget.section == 'overview')
          AdminButton(
            'Lịch sử import',
            secondary: true,
            leading: const Icon(LucideIcons.history, size: 15),
            onPressed: () => context.go('/overview/imports'),
          ),
      ],
      children: [
        if (ref.watch(adminAccountProvider).isLoading)
          const FeedbackPanel('Đang kiểm tra quyền…')
        else if (!allowed)
          const Paper(
            child: FeedbackPanel(
              'Không có quyền. Admin và Chuyên gia nội dung là hai quyền độc lập.',
              tone: AdminNoticeTone.warning,
            ),
          )
        else ...[
          if (error != null) FeedbackPanel(error!, tone: AdminNoticeTone.error),
          if (repository.pending != null)
            Paper(
              borderColor: AdminColors.warningBorder,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Có thao tác chưa rõ kết quả. Không gửi thao tác mới.',
                    style: AdminTypography.bodyStrong(context),
                  ),
                  const SizedBox(height: AdminSpacing.md),
                  AdminButton(
                    'Thử lại đúng yêu cầu',
                    busy: busy,
                    leading: const Icon(LucideIcons.rotateCcw, size: 15),
                    onPressed: () => run((r) => r.retry()),
                  ),
                ],
              ),
            ),
          if (widget.section == 'overview')
            ...ref
                .watch(consoleOverviewProvider)
                .when(
                  loading: () => [_LoadingState('Đang tải…')],
                  error: (e, s) => [
                    Paper(
                      child: FeedbackPanel(
                        errorMessage(e),
                        tone: AdminNoticeTone.error,
                        onRetry: reload,
                      ),
                    ),
                  ],
                  data: (r) => _buildOverview(context, r),
                )
          else ...[
            if (hasSearch || hasStatusFilter)
              Paper(
                padding: const EdgeInsets.all(AdminSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasSearch) ...[
                      LabeledField(
                        'Tìm kiếm',
                        controller: searchController,
                        placeholder: 'Nhập từ khóa, ID hoặc tiêu đề…',
                        leading: Icon(
                          LucideIcons.search,
                          size: 16,
                          color: AdminColors.resolve(
                            context,
                            AdminColors.muted,
                          ),
                        ),
                        onChanged: (_) {},
                        onSubmitted: (_) => _applySearch(),
                        maxLength: 160,
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: AdminButton(
                          'Áp dụng tìm kiếm',
                          compact: true,
                          leading: const Icon(LucideIcons.filter, size: 14),
                          onPressed: _applySearch,
                        ),
                      ),
                    ],
                    if (hasSearch && hasStatusFilter) ...[
                      const SizedBox(height: AdminSpacing.md),
                      Divider(
                        height: 1,
                        color: AdminColors.resolve(context, AdminColors.line),
                      ),
                      const SizedBox(height: AdminSpacing.md),
                    ],
                    if (hasStatusFilter)
                      Wrap(
                        spacing: AdminSpacing.sm,
                        runSpacing: AdminSpacing.sm,
                        children: [
                          for (final value in [
                            null,
                            ...switch (widget.section) {
                              'accounts' => ['ACTIVE', 'LOCKED'],
                              'sources' => [
                                'DRAFT',
                                'PROCESSING',
                                'READY',
                                'ACTIVE',
                                'FAILED',
                                'RETIRED',
                              ],
                              _ => [
                                'OPEN',
                                'IN_REVIEW',
                                'RESOLVED',
                                'REJECTED',
                              ],
                            },
                          ])
                            _FilterChip(
                              label: value ?? 'Tất cả',
                              selected: status == value,
                              onPressed: () {
                                setState(() {
                                  status = value;
                                  after = null;
                                  cursors.clear();
                                });
                              },
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            if (widget.section == 'imports')
              const FeedbackPanel(
                'Nhập gói bằng importer của operator, dry-run mặc định. Không tải ngân hàng kèm đáp án qua Web. Bản ghi dưới đây không phải phê duyệt hay công bố.',
                tone: AdminNoticeTone.info,
              ),
            ...ref
                .watch(consolePageProvider(query))
                .when(
                  loading: () => [_LoadingState('Đang tải…')],
                  error: (e, s) => [
                    Paper(
                      child: FeedbackPanel(
                        errorMessage(e),
                        tone: AdminNoticeTone.error,
                        onRetry: reload,
                      ),
                    ),
                  ],
                  data: (page) => [
                    if (page.items.isEmpty)
                      Paper(
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.inbox,
                              size: 20,
                              color: AdminColors.resolve(
                                context,
                                AdminColors.muted,
                              ),
                            ),
                            const SizedBox(width: AdminSpacing.md),
                            Expanded(
                              child: Text(
                                'Chưa có dữ liệu phù hợp.',
                                style: AdminTypography.body(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    for (final row in page.items) _buildRowCard(context, row),
                    AdminPaginationBar(
                      canPrevious: cursors.isNotEmpty,
                      canNext: page.next != null,
                      onPrevious: () {
                        setState(() => after = cursors.removeLast());
                      },
                      onNext: () {
                        setState(() {
                          cursors.add(after);
                          after = page.next;
                        });
                      },
                    ),
                  ],
                ),
          ],
        ],
      ],
    );
  }

  List<Widget> _buildOverview(BuildContext context, Map<String, dynamic> r) {
    final scalarSpecs = [
      ('accounts', 'Tài khoản', LucideIcons.users, AdminStatusTone.info),
      (
        'locked_accounts',
        'Tài khoản khóa',
        LucideIcons.lock,
        (r['locked_accounts'] is num && (r['locked_accounts'] as num) > 0)
            ? AdminStatusTone.warning
            : AdminStatusTone.neutral,
      ),
      (
        'open_reports',
        'Phản ánh mở',
        LucideIcons.flag,
        (r['open_reports'] is num && (r['open_reports'] as num) > 0)
            ? AdminStatusTone.warning
            : AdminStatusTone.neutral,
      ),
      (
        'expired_ai_jobs',
        'AI jobs quá hạn',
        LucideIcons.clockAlert,
        (r['expired_ai_jobs'] is num && (r['expired_ai_jobs'] as num) > 0)
            ? AdminStatusTone.error
            : AdminStatusTone.neutral,
      ),
      (
        'ai_average_duration_seconds',
        'Thời gian AI trung bình (giây)',
        LucideIcons.gauge,
        AdminStatusTone.neutral,
      ),
    ];
    final breakdownSpecs = [
      (
        'assessments',
        'Phiên đánh giá',
        LucideIcons.clipboardCheck,
        AdminStatusTone.accent,
      ),
      (
        'questions',
        'Ngân hàng câu hỏi',
        LucideIcons.fileText,
        AdminStatusTone.info,
      ),
      (
        'sources',
        'Nguồn tri thức',
        LucideIcons.bookOpen,
        AdminStatusTone.success,
      ),
      ('ai_jobs', 'AI jobs', LucideIcons.cpu, AdminStatusTone.accent),
    ];
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: AdminSpacing.lg),
        child: Row(
          children: [
            Icon(
              LucideIcons.clock,
              size: 15,
              color: AdminColors.resolve(context, AdminColors.muted),
            ),
            const SizedBox(width: AdminSpacing.sm),
            Expanded(
              child: Text(
                'Quan sát tại: ${r['observed_at']}',
                style: AdminTypography.caption(context)
                    .copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
      AdminStatGrid(
        items: [
          for (final (key, label, icon, tone) in scalarSpecs)
            AdminStatItem(
              label: label,
              value: format(r[key]),
              combinedText: '$label: ${format(r[key])}',
              icon: icon,
              tone: tone,
            ),
        ],
      ),
      const AdminSectionHeader(
        kicker: 'PHÂN BỔ THEO TRẠNG THÁI',
        title: 'Chi tiết tài nguyên máy chủ',
      ),
      AdminStatGrid(
        items: [
          for (final (key, label, icon, tone) in breakdownSpecs)
            AdminStatItem(
              label: label,
              // Sum only the status counts explicitly returned by the server.
              value:
                  r[key] is Map && (r[key] as Map).values.every((v) => v is num)
                  ? (r[key] as Map).values
                        .fold<num>(0, (sum, value) => sum + (value as num))
                        .toString()
                  : '—',
              breakdown: r[key] is Map
                  ? Map<String, dynamic>.from(r[key] as Map)
                  : const <String, dynamic>{},
              icon: icon,
              tone: tone,
            ),
        ],
      ),
      const FeedbackPanel(
        'Chi phí thực tế: chưa có dữ liệu đáng tin cậy. Không suy ra chi phí từ reservation.',
        title: 'Trạng thái chi phí thực tế',
        tone: AdminNoticeTone.warning,
      ),
    ];
  }

  Widget _buildRowCard(BuildContext context, Map<String, dynamic> row) {
    final badgeValue =
        (row['status'] ?? row['account_status'] ?? row['outcome'])?.toString();
    final entries = [
      for (final e in row.entries)
        if (consoleFields.containsKey(e.key) && e.value != null) e,
    ];
    final rowActions = actions(row);
    return Paper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (badgeValue != null) ...[
            Wrap(
              spacing: AdminSpacing.sm,
              runSpacing: AdminSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AdminStatusBadge(badgeValue, tone: _statusTone(badgeValue)),
              ],
            ),
            const SizedBox(height: AdminSpacing.md),
          ],
          for (var i = 0; i < entries.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${consoleFields[entries[i].key]}: ${format(entries[i].value)}',
                style: i == 0
                    ? AdminTypography.bodyStrong(context)
                    : AdminTypography.body(context).copyWith(fontSize: 14),
              ),
            ),
          if (rowActions.isNotEmpty) ...[
            const SizedBox(height: AdminSpacing.md),
            Divider(
              height: 1,
              color: AdminColors.resolve(context, AdminColors.line),
            ),
            const SizedBox(height: AdminSpacing.md),
            Wrap(
              spacing: AdminSpacing.sm,
              runSpacing: AdminSpacing.sm,
              children: rowActions,
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> actions(Map<String, dynamic> row) => switch (widget.section) {
    'accounts' => [
      AdminButton(
        row['account_status'] == 'ACTIVE' ? 'Khóa tài khoản' : 'Mở khóa',
        compact: true,
        destructive: row['account_status'] == 'ACTIVE',
        busy: busy,
        leading: Icon(
          row['account_status'] == 'ACTIVE'
              ? LucideIcons.lock
              : LucideIcons.lockOpen,
          size: 14,
        ),
        onPressed: () => command(
          row,
          'status',
          {
            'expected_status': row['account_status'],
            'status': row['account_status'] == 'ACTIVE' ? 'LOCKED' : 'ACTIVE',
            'reason_code': 'ADMINISTRATIVE',
          },
          'Thay đổi quyền truy cập của tài khoản này? Máy chủ kiểm tra Admin cuối cùng.',
        ),
      ),
      for (final role in ['learner', 'expert', 'admin'])
        AdminButton(
          '${(row['roles'] as List).contains(role) ? 'Thu hồi' : 'Cấp'} $role',
          secondary: true,
          compact: true,
          busy: busy,
          onPressed: () => command(
            row,
            'role',
            {
              'expected_status': row['account_status'],
              'expected_roles': row['roles'],
              'role': role,
              'grant': !(row['roles'] as List).contains(role),
              'reason_code': 'ADMINISTRATIVE',
            },
            'Xác nhận thay đổi quyền $role? Quyền Admin không tự cấp quyền Expert.',
          ),
        ),
    ],
    'reports' => [
      AdminButton(
        'Xem câu hỏi',
        secondary: true,
        compact: true,
        leading: const Icon(LucideIcons.externalLink, size: 14),
        onPressed: () => context.go('/questions/${row['question_version_id']}'),
      ),
      if (['OPEN', 'IN_REVIEW'].contains(row['status']))
        AdminButton(
          'Xử lý phản ánh',
          compact: true,
          busy: busy,
          leading: const Icon(LucideIcons.gavel, size: 14),
          onPressed: () async {
            final origin = ref.read(consoleRepositoryProvider);
            final session = ref.read(adminSessionProvider);
            final reduced = AdminMotion.resolve(context) == Duration.zero;
            final decision = await showShadDialog<(String, String)>(
              context: context,
              animateIn: reduced ? const [] : null,
              animateOut: reduced ? const [] : null,
              builder: (_) => const ReportDialog(),
            );
            if (decision != null &&
                mounted &&
                identical(origin, ref.read(consoleRepositoryProvider)) &&
                identical(session, ref.read(adminSessionProvider))) {
              await command(
                row,
                'resolve',
                {
                  'expected_status': row['status'],
                  'status': decision.$1,
                  'resolution': decision.$2,
                  'reason_code': 'QUALITY',
                },
                'Ghi quyết định cho đúng phiên bản câu hỏi. Không sửa điểm hoặc lịch sử đánh giá.',
              );
            }
          },
        ),
    ],
    'sources' => [
      if (row['status'] == 'READY')
        AdminButton(
          'Kích hoạt nguồn',
          compact: true,
          busy: busy,
          leading: const Icon(LucideIcons.check, size: 14),
          onPressed: () async {
            final origin = ref.read(consoleRepositoryProvider);
            final session = ref.read(adminSessionProvider);
            if (await confirmAction(
                      context,
                      'Kích hoạt nguồn',
                      'Máy chủ sẽ kiểm tra manifest, nguồn gốc và chỉ mục trước khi kích hoạt.',
                      destructive: false,
                    ) !=
                    true ||
                !mounted) {
              return;
            }
            if (!identical(origin, ref.read(consoleRepositoryProvider)) ||
                !identical(session, ref.read(adminSessionProvider))) {
              return;
            }
            await run(
              (r) => r.command('knowledge/sources/${row['id']}/activate', {}),
            );
          },
        ),
      if (row['status'] == 'ACTIVE')
        AdminButton(
          'Thu hồi nguồn',
          compact: true,
          destructive: true,
          busy: busy,
          leading: const Icon(LucideIcons.archive, size: 14),
          onPressed: () => command(
            row,
            'retire',
            {
              'expected_status': 'ACTIVE',
              'expected_checksum': row['checksum'],
              'reason_code': 'OUTDATED',
            },
            'Nguồn sẽ bị loại khỏi truy xuất mới. Lộ trình phụ thuộc có thể cần phục hồi; lịch sử được giữ nguyên.',
          ),
        ),
    ],
    _ => [],
  };
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onPressed,
  });
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final bg = AdminColors.resolve(
      context,
      selected ? AdminColors.interactivePrimary : AdminColors.inputSurface,
    );
    final fg = AdminColors.resolve(
      context,
      selected ? AdminColors.onInteractivePrimary : AdminColors.headingInk,
    );
    final border = AdminColors.resolve(
      context,
      selected ? AdminColors.interactivePrimary : AdminColors.line,
    );
    final radius = BorderRadius.circular(AdminRadius.pill);
    return Semantics(
      button: true,
      selected: selected,
      child: ShadButton.outline(
        height: 0,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        backgroundColor: bg,
        hoverBackgroundColor: selected
            ? bg.withValues(alpha: .92)
            : AdminColors.resolve(context, AdminColors.tint),
        foregroundColor: fg,
        hoverForegroundColor: fg,
        decoration: ShadDecoration(
          border: ShadBorder.all(color: border, width: 1, radius: radius),
          secondaryFocusedBorder: ShadBorder.none,
          disableSecondaryBorder: true,
        ),
        onPressed: onPressed,
        child: Text(
          label,
          style: AdminTypography.caption(context)
              .copyWith(fontWeight: FontWeight.w600, color: fg),
        ),
      ),
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Paper(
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
        Expanded(child: Text(label, style: AdminTypography.body(context))),
      ],
    ),
  );
}

String format(dynamic v) => v == null
    ? 'Chưa có dữ liệu'
    : v is Map
    ? v.entries.map((e) => '${e.key}: ${e.value}').join(' · ')
    : v is List
    ? v.join(', ')
    : '$v';

class ReportDialog extends StatefulWidget {
  const ReportDialog({super.key});
  @override
  State<ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<ReportDialog> {
  final text = TextEditingController();
  String status = 'RESOLVED';

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ShadDialog(
    title: Text(
      'Quyết định chuyên gia',
      style: AdminTypography.cardTitle(context),
    ),
    description: Text(
      'Chọn kết quả xử lý và ghi rõ căn cứ chuyên môn cho phản ánh này.',
      style: AdminTypography.caption(context),
    ),
    actions: [
      AdminButton(
        'Hủy',
        secondary: true,
        onPressed: () => Navigator.pop(context),
      ),
      AdminButton(
        'Tiếp tục',
        onPressed: text.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, (status, text.text.trim())),
      ),
    ],
    child: Padding(
      padding: const EdgeInsets.only(top: AdminSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AdminSpacing.sm,
            runSpacing: AdminSpacing.sm,
            children: [
              for (final s in ['IN_REVIEW', 'RESOLVED', 'REJECTED'])
                _FilterChip(
                  label: '${status == s ? '✓ ' : ''}$s',
                  selected: status == s,
                  onPressed: () => setState(() => status = s),
                ),
            ],
          ),
          const SizedBox(height: AdminSpacing.lg),
          LabeledField(
            'Căn cứ và cách xử lý',
            controller: text,
            placeholder: 'Mô tả căn cứ chuyên môn và hướng xử lý…',
            maxLines: 4,
            maxLength: 2000,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    ),
  );
}
