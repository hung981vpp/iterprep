import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../../shared/widgets/admin_empty_state.dart';
import '../../../shared/widgets/admin_avatar.dart';
import '../../../shared/widgets/admin_list_page.dart';
import '../../../shared/widgets/admin_scroll_view.dart';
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
  'accounts': 'Quản lý trạng thái tài khoản và các quyền người học, chuyên gia, quản trị viên.',
  'reports':
      'Xem xét và xử lý phản ánh của người học gắn với đúng phiên bản câu hỏi.',
  'sources': 'Quản lý tài liệu, dữ liệu tìm kiếm và trạng thái sử dụng của nguồn tri thức.',
  'audit': 'Tra cứu lịch sử thao tác quản trị, người thực hiện, kết quả và mã lý do.',
  'imports': 'Theo dõi các gói câu hỏi đã nhập.',
};

const _consoleHelpSteps = {
  'accounts': [
    'Tìm tài khoản theo tên hoặc mã.',
    'Dùng menu ⋯ để xem, khóa/mở khóa hoặc đổi quyền.',
  ],
  'reports': [
    'Lọc phản ánh, chọn Xem câu hỏi để kiểm tra.',
    'Chọn Xử lý phản ánh, ghi lý do và kết quả rồi xác nhận.',
  ],
  'sources': [
    'Tìm tài liệu hoặc chọn Nhập nguồn có chỉ mục để thêm.',
    'Theo dõi xử lý; kích hoạt khi nguồn đủ điều kiện.',
  ],
  'audit': [
    'Tìm theo từ khóa hoặc mã liên quan.',
    'Mở chi tiết để xem ai đã làm gì và khi nào.',
  ],
  'imports': [
    'Kiểm tra tên gói, phiên bản và số câu đã nhập.',
    'Mở chi tiết để xem kết quả từng lần nhập.',
  ],
};
const _consoleHelpNotes = {
  'accounts': [
    'Quyền chuyên gia được cấp riêng. Khóa tài khoản vẫn giữ dữ liệu học tập.',
  ],
  'reports': [
    'Chỉ chuyên gia được xử lý. Quyết định không tự sửa câu hỏi hay điểm.',
  ],
  'sources': [
    'Cần quyền sử dụng tài liệu. Xử lý có thể tốn phí AI; thu hồi vẫn giữ lịch sử.',
  ],
  'audit': ['Chỉ xem, không sửa hoặc xóa nhật ký.'],
  'imports': [
    'Nhập gói qua công cụ riêng. Câu hỏi vẫn cần kiểm duyệt trước khi sử dụng.',
  ],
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
  'id': 'Mã định danh',
  'indexes': 'Dữ liệu tìm kiếm (mã / trạng thái / số đoạn)',
  'display_name': 'Tên hiển thị',
  'updated_at': 'Cập nhật hồ sơ',
  'last_mobile_login_at': 'Đăng nhập Mobile',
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

const _filterLabels = {
  'ACTIVE': 'Đang hoạt động',
  'LOCKED': 'Đã khóa',
  'DRAFT': 'Bản nháp',
  'PROCESSING': 'Đang xử lý',
  'READY': 'Sẵn sàng',
  'FAILED': 'Thất bại',
  'RETIRED': 'Ngừng sử dụng',
  'ALLOWED': 'Được phép',
  'DENIED': 'Bị từ chối',
  'SUCCESS': 'Thành công',
  'ERROR': 'Có lỗi',
  'OPEN': 'Mới',
  'IN_REVIEW': 'Đang xem xét',
  'RESOLVED': 'Đã xử lý',
  'REJECTED': 'Từ chối',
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

  bool get hasFilters =>
      status != null ||
      (search?.isNotEmpty ?? false) ||
      searchController.text.isNotEmpty;

  void clearFilters() {
    searchController.clear();
    setState(() {
      search = status = after = null;
      cursors.clear();
    });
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
    final pageActions = <Widget>[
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
          'Quản lý và tạo lại dữ liệu tìm kiếm',
          secondary: true,
          leading: const Icon(LucideIcons.database, size: 15),
          onPressed: () => context.go('/settings/ai/indexes'),
        ),
      if (widget.section == 'overview')
        AdminButton(
          'Lịch sử nhập',
          secondary: true,
          leading: const Icon(LucideIcons.history, size: 15),
          onPressed: () => context.go('/overview/imports'),
        ),
    ];
    final controls = <Widget>[
      if (hasSearch) ...[
        SizedBox(
          width: 280,
          child: KiteInput(
            semanticLabel: 'Tìm kiếm',
            controller: searchController,
            placeholder: widget.section == 'accounts'
                ? 'Tìm tên hoặc mã tài khoản…'
                : 'Nhập từ khóa, ID hoặc tiêu đề…',
            leading: const Icon(LucideIcons.search, size: 16),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _applySearch(),
            inputFormatters: [LengthLimitingTextInputFormatter(160)],
          ),
        ),
        AdminButton(
          'Tìm kiếm',
          compact: true,
          leading: const Icon(LucideIcons.search, size: 14),
          onPressed: _applySearch,
        ),
      ],
      if (hasStatusFilter)
        AdminDropdown(
          'Trạng thái: ${_filterLabels[status] ?? 'Tất cả'}',
          value: status ?? '',
          leading: const Icon(LucideIcons.listFilter, size: 14),
          choices: {
            '': 'Tất cả',
            for (final value in switch (widget.section) {
              'accounts' => ['ACTIVE', 'LOCKED'],
              'sources' => [
                'DRAFT',
                'PROCESSING',
                'READY',
                'ACTIVE',
                'FAILED',
                'RETIRED',
              ],
              _ => ['OPEN', 'IN_REVIEW', 'RESOLVED', 'REJECTED'],
            })
              value: _filterLabels[value]!,
          },
          onChanged: (value) => setState(() {
            status = value.isEmpty ? null : value;
            after = null;
            cursors.clear();
          }),
        ),
      if (hasFilters)
        AdminButton(
          'Xóa bộ lọc',
          secondary: true,
          leading: const Icon(LucideIcons.filterX, size: 14),
          onPressed: clearFilters,
        ),
    ];
    if (useAdminListTable(context)) {
      final notice = <Widget>[
        if (error != null)
          AdminToastNotice(error!, tone: AdminNoticeTone.error),
        if (repository.pending != null)
          FeedbackPanel(
            'Chưa rõ thao tác trước đã hoàn tất hay chưa. Hãy kiểm tra lại thao tác đó trước khi thực hiện việc khác.',
            tone: AdminNoticeTone.warning,
            onRetry: busy ? null : () => run((r) => r.retry()),
          ),
        if (widget.section == 'imports')
          const FeedbackPanel(
            'Người vận hành nhập gói qua công cụ nhập liệu. Lịch sử nhập không thay thế việc duyệt và công bố nội dung.',
          ),
      ];
      Widget? access;
      if (ref.watch(adminAccountProvider).isLoading) {
        access = const AdminSkeleton(label: 'Đang kiểm tra quyền…');
      } else if (!allowed) {
        access = const FeedbackPanel(
          'Bạn chưa có quyền thực hiện thao tác này. Quyền quản trị viên và chuyên gia nội dung được cấp riêng.',
          tone: AdminNoticeTone.warning,
        );
      }
      if (widget.section == 'overview') {
        return AdminScrollView(
          padding: const EdgeInsets.all(KiteSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final heading = Semantics(
                    header: true,
                    child: Text(
                      'Tổng quan hệ thống',
                      style: KiteText.of(context).h3,
                    ),
                  );
                  final actions = Wrap(
                    spacing: KiteSpace.sm,
                    runSpacing: KiteSpace.sm,
                    children: pageActions,
                  );
                  if (box.maxWidth < 780 ||
                      MediaQuery.textScalerOf(context).scale(14) > 18) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        heading,
                        const SizedBox(height: KiteSpace.lg),
                        actions,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: heading),
                      const SizedBox(width: KiteSpace.lg),
                      actions,
                    ],
                  );
                },
              ),
              const SizedBox(height: KiteSpace.lg),
              if (access == null) ...notice,
              if (access != null)
                access
              else
                ...ref
                    .watch(consoleOverviewProvider)
                    .when(
                      loading: () => [
                        const AdminSkeleton(
                          layout: AdminSkeletonLayout.overview,
                        ),
                      ],
                      error: (e, _) => [
                        FeedbackPanel(
                          errorMessage(e),
                          tone: AdminNoticeTone.error,
                          onRetry: reload,
                        ),
                      ],
                      data: (r) => _buildOverview(context, r),
                    ),
            ],
          ),
        );
      }
      final page = access == null
          ? ref.watch(consolePageProvider(query))
          : null;
      return AdminListPage(
        description: _consoleSubtitles[widget.section],
        helpTitle:
            'Hướng dẫn ${consoleTitles[widget.section]?.toLowerCase() ?? 'sử dụng'}',
        helpSteps: _consoleHelpSteps[widget.section] ?? const [],
        helpNotes: _consoleHelpNotes[widget.section] ?? const [],
        header: access == null
            ? [
                ...notice,
                if (widget.section == 'accounts' && page?.asData != null)
                  _accountSummary(page!.asData!.value.items),
              ]
            : const [],
        toolbar: [...controls, ...pageActions],
        footer: page?.asData == null
            ? null
            : Row(
                children: [
                  Expanded(
                    child: Text(
                      '${page!.asData!.value.items.length} bản ghi trên trang này',
                      style: KiteText.of(context).muted,
                    ),
                  ),
                  _pagination(page.asData!.value),
                ],
              ),
        child:
            access ??
            page!.when(
              loading: () => const AdminSkeleton.table(),
              error: (e, _) => FeedbackPanel(
                errorMessage(e),
                tone: AdminNoticeTone.error,
                onRetry: reload,
              ),
              data: (p) => p.items.isEmpty ? _emptyState() : _table(p.items),
            ),
      );
    }
    return AdminPage(
      eyebrow: _consoleEyebrows[widget.section] ?? 'ITERPREP · QUẢN TRỊ',
      title: consoleTitles[widget.section]!,
      subtitle: _consoleSubtitles[widget.section],
      actions: pageActions,
      children: [
        if (ref.watch(adminAccountProvider).isLoading)
          const AdminSkeleton(label: 'Đang kiểm tra quyền…')
        else if (!allowed)
          const Paper(
            child: FeedbackPanel(
              'Bạn chưa có quyền thực hiện thao tác này. Quyền quản trị viên và chuyên gia nội dung được cấp riêng.',
              tone: AdminNoticeTone.warning,
            ),
          )
        else ...[
          if (error != null)
            AdminToastNotice(error!, tone: AdminNoticeTone.error),
          if (repository.pending != null)
            Paper(
              borderColor: AdminColors.warningBorder,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Chưa rõ thao tác trước đã hoàn tất hay chưa. Hãy kiểm tra lại thao tác đó trước khi thực hiện việc khác.',
                    style: AdminTypography.bodyStrong(context),
                  ),
                  const SizedBox(height: AdminSpacing.md),
                  AdminButton(
                    'Thử lại thao tác trước',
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
                  loading: () => [
                    const AdminSkeleton(layout: AdminSkeletonLayout.overview),
                  ],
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
                child: Wrap(
                  spacing: AdminSpacing.sm,
                  runSpacing: AdminSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: controls,
                ),
              ),
            if (widget.section == 'imports')
              const FeedbackPanel(
                'Người vận hành nhập gói qua công cụ nhập liệu và kiểm tra thử trước khi ghi. Không tải ngân hàng kèm đáp án qua trang này. Nhập thành công không thay thế việc duyệt và công bố nội dung.',
                tone: AdminNoticeTone.info,
              ),
            ...ref
                .watch(consolePageProvider(query))
                .when(
                  loading: () => [const AdminSkeleton.cards()],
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
                    if (page.items.isEmpty) _emptyState(),
                    for (final row in page.items) _buildRowCard(context, row),
                    _pagination(page),
                  ],
                ),
          ],
        ],
      ],
    );
  }

  Widget _emptyState() => AdminEmptyState(
    title: hasFilters
        ? 'Không tìm thấy kết quả phù hợp'
        : 'Chưa có dữ liệu phù hợp.',
    description: hasFilters
        ? 'Thử đổi từ khóa hoặc xóa bộ lọc để xem lại danh sách.'
        : 'Các bản ghi sẽ xuất hiện tại đây khi có dữ liệu.',
    actionLabel: hasFilters ? 'Xóa bộ lọc' : null,
    onAction: hasFilters ? clearFilters : null,
  );

  Widget _pagination(ConsolePage page) => AdminPaginationBar(
    canPrevious: cursors.isNotEmpty,
    canNext: page.next != null,
    onPrevious: () => setState(() => after = cursors.removeLast()),
    onNext: () => setState(() {
      cursors.add(after);
      after = page.next;
    }),
  );

  Widget _table(List<Map<String, dynamic>> rows) {
    final fields = switch (widget.section) {
      'accounts' => [
        'display_name',
        'roles',
        'account_status',
        'last_mobile_login_at',
        'id',
      ],
      'audit' => [
        'action',
        'entity_type',
        'actor_user_id',
        'outcome',
        'created_at',
      ],
      'imports' => [
        'package_name',
        'package_version',
        'data_class',
        'item_count',
        'created_at',
      ],
      'reports' => ['reason', 'status', 'question_version_id', 'created_at'],
      _ => ['title', 'status', 'version', 'chunk_count'],
    };
    return KiteDataTable(
      key: ValueKey((
        widget.section,
        Object.hashAll(rows.map((r) => r.toString())),
        busy,
      )),
      paginate: false,
      columns: [
        for (final field in fields)
          TrinaColumn(
            title: widget.section == 'accounts'
                ? const {
                        'display_name': 'Tài khoản',
                        'account_status': 'Trạng thái',
                        'id': 'Mã tài khoản',
                      }[field] ??
                      consoleFields[field]!
                : consoleFields[field]!,
            field: field,
            width: widget.section == 'accounts'
                ? const {
                    'display_name': 300.0,
                    'roles': 360.0,
                    'account_status': 190.0,
                    'updated_at': 240.0,
                    'last_mobile_login_at': 240.0,
                    'id': 260.0,
                  }[field]!
                : field == fields.first
                ? 300
                : 220,
            type: TrinaColumnType.text(),
            readOnly: true,
            enableSorting: false,
            enableColumnDrag: false,
            enableContextMenu: false,
            renderer: widget.section == 'accounts' && field == 'display_name'
                ? (cell) => _accountIdentity(rows[cell.rowIdx])
                : widget.section == 'accounts' && field == 'roles'
                ? (cell) => _accountRoles(rows[cell.rowIdx], compact: true)
                : widget.section == 'accounts' &&
                      field == 'last_mobile_login_at'
                ? (cell) => KiteTooltip(
                    message: _mobileLoginDate(
                      rows[cell.rowIdx]['last_mobile_login_at'],
                    ),
                    child: Text(
                      _mobileLoginDate(
                        rows[cell.rowIdx]['last_mobile_login_at'],
                        dateOnly: true,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                : widget.section == 'accounts' && field == 'id'
                ? (cell) => KiteTooltip(
                    message: rows[cell.rowIdx]['id'].toString(),
                    child: Text(
                      rows[cell.rowIdx]['id'].toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KiteText.of(context).muted.copyWith(fontSize: 12),
                    ),
                  )
                : ['status', 'account_status', 'outcome'].contains(field)
                ? (cell) => Align(
                    alignment: Alignment.centerLeft,
                    child: AdminStatusBadge(
                      _filterLabels[cell.cell.value.toString()] ??
                          format(cell.cell.value),
                      tone: _statusTone(cell.cell.value.toString()),
                    ),
                  )
                : null,
          ),
        TrinaColumn(
          title: widget.section == 'accounts' ? 'Thao tác' : '',
          field: '_menu',
          width: widget.section == 'accounts' ? 112 : 64,
          minWidth: widget.section == 'accounts' ? 112 : 64,
          type: TrinaColumnType.text(),
          readOnly: true,
          enableSorting: false,
          enableColumnDrag: false,
          enableContextMenu: false,
          enableDropToResize: false,
          renderer: (cell) => _rowMenu(rows[cell.rowIdx]),
        ),
      ],
      rows: [
        for (final row in rows)
          TrinaRow(
            cells: {
              for (final field in fields)
                field: TrinaCell(
                  value: row[field] == null
                      ? '—'
                      : format(
                          row[field],
                          field: field == 'roles' ? field : null,
                        ),
                ),
              '_menu': TrinaCell(value: ''),
            },
          ),
      ],
    );
  }

  String _accountDate(dynamic raw, {bool dateOnly = false}) {
    final date = DateTime.tryParse(raw?.toString() ?? '')?.toUtc();
    if (date == null) return 'Chưa có thông tin';
    String two(int n) => n.toString().padLeft(2, '0');
    if (dateOnly) return '${two(date.day)}/${two(date.month)}/${date.year}';
    return '${two(date.hour)}:${two(date.minute)} · ${two(date.day)}/${two(date.month)}/${date.year} UTC';
  }

  String _mobileLoginDate(dynamic raw, {bool dateOnly = false}) =>
      DateTime.tryParse(raw?.toString() ?? '') == null
      ? 'Chưa ghi nhận'
      : _accountDate(raw, dateOnly: dateOnly);

  Widget _accountSummary(List<Map<String, dynamic>> rows) {
    final completeRoles = rows.every((row) => row['roles'] is List);
    final completeStatus = rows.every(
      (row) => const ['ACTIVE', 'LOCKED'].contains(row['account_status']),
    );
    String roleCount(String role) => completeRoles
        ? rows
              .where((row) => (row['roles'] as List).contains(role))
              .length
              .toString()
        : '—';
    return Wrap(
      spacing: KiteSpace.sm,
      runSpacing: KiteSpace.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Trang đang xem',
          style: KiteText.of(context).muted.copyWith(fontSize: 12),
        ),
        KiteBadge('${rows.length} tài khoản'),
        KiteBadge(
          '${completeStatus ? rows.where((row) => row['account_status'] == 'ACTIVE').length : '—'} hoạt động',
        ),
        KiteBadge(
          '${completeStatus ? rows.where((row) => row['account_status'] == 'LOCKED').length : '—'} đã khóa',
        ),
        KiteBadge('${roleCount('admin')} quản trị viên'),
        KiteBadge('${roleCount('expert')} chuyên gia'),
      ],
    );
  }

  Widget _accountRoles(Map<String, dynamic> row, {bool compact = false}) {
    final raw = row['roles'];
    if (raw is! List) return const KiteBadge('Chưa có thông tin');
    final roles = [for (final role in raw) role.toString()]
      ..sort((a, b) {
        const priority = {'admin': 0, 'expert': 1, 'learner': 2};
        final order = (priority[a] ?? 3).compareTo(priority[b] ?? 3);
        return order == 0 ? a.compareTo(b) : order;
      });
    if (roles.isEmpty) return const KiteBadge('Chưa có quyền');
    Widget badge(String role) => AdminStatusBadge(
      _roleLabels[role] ?? role,
      tone: role == 'admin'
          ? AdminStatusTone.accent
          : role == 'expert'
          ? AdminStatusTone.info
          : AdminStatusTone.neutral,
    );
    if (!compact) {
      return Wrap(
        spacing: KiteSpace.sm,
        runSpacing: KiteSpace.sm,
        children: roles.map(badge).toList(),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final expanded =
            box.maxWidth >= 340 &&
            MediaQuery.textScalerOf(context).scale(14) <= 17;
        return Align(
          alignment: Alignment.centerLeft,
          child: KiteTooltip(
            message: roles.map((role) => _roleLabels[role] ?? role).join(', '),
            child: expanded
                ? Wrap(
                    spacing: KiteSpace.xs,
                    children: roles.map(badge).toList(),
                  )
                : box.maxWidth < 180 ||
                      MediaQuery.textScalerOf(context).scale(14) > 17
                ? KiteBadge('${roles.length} quyền')
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      badge(roles.first),
                      if (roles.length > 1) ...[
                        const SizedBox(width: KiteSpace.xs),
                        KiteBadge('+${roles.length - 1}'),
                      ],
                    ],
                  ),
          ),
        );
      },
    );
  }

  void _openAccountDetails(Map<String, dynamic> row) {
    if (busy || !ref.read(consoleAllowedProvider('accounts'))) return;
    final origin = ref.read(consoleRepositoryProvider);
    final session = ref.read(adminSessionProvider);
    final reduced = AdminMotion.resolve(context) == Duration.zero;
    showShadSheet<void>(
      context: context,
      side: ShadSheetSide.right,
      animateIn: reduced ? const [] : null,
      animateOut: reduced ? const [] : null,
      builder: (sheetContext) => ShadSheet(
        constraints: const BoxConstraints(maxWidth: 540),
        title: const Text('Chi tiết tài khoản'),
        actions: [
          AdminButton(
            'Đóng',
            secondary: true,
            onPressed: () => Navigator.of(sheetContext).pop(),
          ),
        ],
        child: Consumer(
          builder: (context, modalRef, _) {
            final valid =
                identical(origin, modalRef.watch(consoleRepositoryProvider)) &&
                identical(session, modalRef.watch(adminSessionProvider)) &&
                modalRef.watch(consoleAllowedProvider('accounts'));
            return SizedBox(
              width: 490,
              child: valid
                  ? _accountDetails(
                      context,
                      row,
                      own: row['id'] == modalRef.watch(adminUserIdProvider),
                    )
                  : const Text(
                      'Phiên đã thay đổi. Đóng cửa sổ và tải lại dữ liệu của tài khoản hiện tại.',
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _accountDetails(
    BuildContext context,
    Map<String, dynamic> row, {
    bool own = false,
  }) {
    final t = KiteText.of(context);
    final colors = KiteColors.of(context);
    final id = row['id'].toString();
    final state = row['account_status']?.toString();
    final roles = row['roles'] as List?;
    const descriptions = {
      'learner': 'Chọn mục tiêu, đánh giá và học tập.',
      'expert': 'Biên soạn, kiểm duyệt nội dung và quản lý nguồn tri thức.',
      'admin': 'Quản lý tài khoản, cấu hình AI và theo dõi vận hành.',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KiteSpace.lg),
      child: Column(
        key: ValueKey('account-details-$id'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AdminAvatar(
                id: id,
                name: row['display_name'] as String? ?? 'Tài khoản',
                url: row['avatar_url'] as String?,
                size: 52,
              ),
              const SizedBox(width: KiteSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row['display_name'] as String? ?? 'Chưa có tên hiển thị',
                      style: t.h4.copyWith(color: colors.foreground),
                    ),
                    const SizedBox(height: KiteSpace.sm),
                    Wrap(
                      spacing: KiteSpace.sm,
                      runSpacing: KiteSpace.sm,
                      children: [
                        AdminStatusBadge(
                          _filterLabels[state] ?? 'Chưa có trạng thái',
                          tone: _statusTone(state),
                        ),
                        if (own) const KiteBadge('Tài khoản của bạn'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KiteSpace.lg),
          const KiteSeparator(),
          const SizedBox(height: KiteSpace.lg),
          Text(
            'Thông tin tài khoản',
            style: t.small.copyWith(color: colors.foreground),
          ),
          const SizedBox(height: KiteSpace.lg),
          Text('Mã định danh', style: t.muted.copyWith(fontSize: 12)),
          const SizedBox(height: KiteSpace.xs),
          SelectableText(
            id,
            style: t.p.copyWith(fontSize: 13, color: colors.foreground),
          ),
          const SizedBox(height: KiteSpace.lg),
          Text(
            'Đăng nhập Mobile gần nhất',
            style: t.muted.copyWith(fontSize: 12),
          ),
          const SizedBox(height: KiteSpace.xs),
          Text(
            _mobileLoginDate(row['last_mobile_login_at']),
            style: t.p.copyWith(fontSize: 13, color: colors.foreground),
          ),
          const SizedBox(height: KiteSpace.xs),
          Text(
            'Chỉ tính phiên Mobile đã được ghi nhận, không bao gồm Admin.',
            style: t.muted.copyWith(fontSize: 12),
          ),
          const SizedBox(height: KiteSpace.lg),
          Text('Cập nhật hồ sơ', style: t.muted.copyWith(fontSize: 12)),
          const SizedBox(height: KiteSpace.xs),
          Text(
            _accountDate(row['updated_at']),
            style: t.p.copyWith(fontSize: 13, color: colors.foreground),
          ),
          const SizedBox(height: KiteSpace.xs),
          Text(
            'Đây không phải thời điểm đăng nhập gần nhất.',
            style: t.muted.copyWith(fontSize: 12),
          ),
          const SizedBox(height: KiteSpace.lg),
          const KiteSeparator(),
          const SizedBox(height: KiteSpace.lg),
          Text(
            'Quyền được cấp',
            style: t.small.copyWith(color: colors.foreground),
          ),
          const SizedBox(height: KiteSpace.sm),
          for (final entry in descriptions.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KiteSpace.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: KiteSpace.sm,
                    runSpacing: KiteSpace.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        _roleLabels[entry.key]!,
                        style: t.small.copyWith(color: colors.foreground),
                      ),
                      AdminStatusBadge(
                        roles == null
                            ? 'Chưa có dữ liệu'
                            : roles.contains(entry.key)
                            ? 'Đã cấp'
                            : 'Chưa cấp',
                        tone: roles?.contains(entry.key) == true
                            ? AdminStatusTone.info
                            : AdminStatusTone.neutral,
                      ),
                    ],
                  ),
                  const SizedBox(height: KiteSpace.xs),
                  Text(entry.value, style: t.muted.copyWith(fontSize: 13)),
                ],
              ),
            ),
          const SizedBox(height: KiteSpace.sm),
          Text(
            'Quyền quản trị và chuyên gia được cấp riêng.',
            style: t.muted.copyWith(fontSize: 12),
          ),
          const SizedBox(height: KiteSpace.lg),
          const KiteSeparator(),
          const SizedBox(height: KiteSpace.lg),
          Text(
            'Quyền truy cập',
            style: t.small.copyWith(color: colors.foreground),
          ),
          const SizedBox(height: KiteSpace.sm),
          Text(
            state == 'LOCKED'
                ? 'Quyền truy cập ứng dụng đang bị khóa. Dữ liệu học tập vẫn được giữ.'
                : state == 'ACTIVE'
                ? 'Có thể sử dụng các chức năng theo quyền được cấp.'
                : 'Chưa có thông tin trạng thái truy cập.',
            style: t.muted.copyWith(fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _accountIdentity(Map<String, dynamic> row) => Row(
    children: [
      AdminAvatar(
        id: row['id'] as String,
        name: row['display_name'] as String? ?? 'Tài khoản',
        url: row['avatar_url'] as String?,
      ),
      const SizedBox(width: KiteSpace.sm),
      Expanded(
        child: Text(
          row['display_name'] as String? ?? 'Tài khoản',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      if (row['id'] == ref.read(adminUserIdProvider)) ...[
        const SizedBox(width: KiteSpace.sm),
        const KiteBadge('Bạn'),
      ],
    ],
  );

  Widget _rowMenu(Map<String, dynamic> row) {
    final origin = ref.read(consoleRepositoryProvider);
    final session = ref.read(adminSessionProvider);
    bool current() =>
        mounted &&
        !busy &&
        identical(origin, ref.read(consoleRepositoryProvider)) &&
        identical(session, ref.read(adminSessionProvider));
    return Center(
      child: KiteMenu(
        trigger: (context, open) => KiteTooltip(
          message: 'Thao tác',
          child: ShadIconButton.ghost(
            icon: const Icon(LucideIcons.ellipsis, size: 16),
            enabled: !busy,
            onPressed: open,
            // The row ID keeps multiple equal display names distinguishable.
            key: ValueKey('console-row-${row['id']}'),
          ),
        ),
        items: [
          KiteMenuItem(
            label: 'Xem chi tiết',
            icon: LucideIcons.eye,
            onPressed: () {
              if (!current()) return;
              if (widget.section == 'accounts') {
                _openAccountDetails(row);
                return;
              }
              showShadDialog<void>(
                context: context,
                builder: (_) => Consumer(
                  builder: (context, modalRef, _) {
                    final valid =
                        identical(
                          origin,
                          modalRef.watch(consoleRepositoryProvider),
                        ) &&
                        identical(
                          session,
                          modalRef.watch(adminSessionProvider),
                        );
                    return ShadDialog(
                      title: Text(
                        valid ? 'Chi tiết bản ghi' : 'Phiên đã thay đổi',
                      ),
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
                            ? _buildRowCard(context, row, readOnly: true)
                            : const Text(
                                'Đóng cửa sổ và tải lại dữ liệu của tài khoản hiện tại.',
                              ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
          for (final action in actions(row))
            KiteMenuItem(
              label: action.label,
              icon: action.leading is Icon
                  ? (action.leading as Icon).icon
                  : null,
              destructive: action.destructive,
              onPressed: busy || action.onPressed == null
                  ? null
                  : () {
                      if (current()) action.onPressed!();
                    },
            ),
        ],
      ),
    );
  }

  List<Widget> _buildOverview(BuildContext context, Map<String, dynamic> r) {
    final t = KiteText.of(context);
    final c = KiteColors.of(context);
    final canReview = ref.watch(consoleAllowedProvider('reports'));
    Map<String, num>? counts(String key) {
      final raw = r[key];
      if (raw is! Map ||
          raw.values.any((v) => v is! num || !v.isFinite || v < 0)) {
        return null;
      }
      return {for (final e in raw.entries) e.key.toString(): e.value as num};
    }

    num? total(String key) => counts(key)?.values.fold<num>(0, (a, b) => a + b);
    num? metric(String key) {
      final value = r[key];
      return value is num && value.isFinite && value >= 0 ? value : null;
    }

    num? stateCount(String key, String state) {
      final data = counts(key);
      return data == null ? null : data[state] ?? 0;
    }

    String number(num? value) => value == null ? '—' : format(value);
    const labels = {
      'COMPLETED': 'Hoàn thành',
      'IN_PROGRESS': 'Đang đánh giá',
      'PAUSED': 'Tạm dừng',
      'CANCELLED': 'Đã hủy',
      'EXPIRED': 'Hết hạn',
      'APPROVED': 'Đã duyệt',
      'IN_REVIEW': 'Chờ duyệt',
      'DRAFT': 'Bản nháp',
      'REJECTED': 'Từ chối',
      'ACTIVE': 'Đang sử dụng',
      'READY': 'Sẵn sàng',
      'PROCESSING': 'Đang xử lý',
      'FAILED': 'Thất bại',
      'RETIRED': 'Ngừng sử dụng',
      'QUEUED': 'Đang chờ',
      'RUNNING': 'Đang chạy',
      'SUCCEEDED': 'Hoàn tất',
    };
    // Categorical colors from Kite; these counts are not a time series.
    const colors = [
      Color(0xFF0C6B62),
      Color(0xFF2A9D8F),
      Color(0xFFC08A19),
      Color(0xFF0663CE),
      Color(0xFFB03D0B),
    ];
    Widget fact(String label, String value, {bool prominent = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: KiteSpace.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(label, style: t.muted)),
              const SizedBox(width: KiteSpace.md),
              Text(
                value,
                style: (prominent ? t.h4 : t.small).copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
    Widget states(String key, String empty, {bool donut = false}) {
      final data = counts(key);
      final sum = total(key);
      if (data == null || sum == 0) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: KiteSpace.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                data == null ? LucideIcons.circleHelp : LucideIcons.inbox,
                size: 18,
                color: c.mutedForeground,
              ),
              const SizedBox(width: KiteSpace.sm),
              Expanded(
                child: Text(
                  data == null ? 'Chưa có số liệu từ máy chủ' : empty,
                  style: t.muted,
                ),
              ),
            ],
          ),
        );
      }
      return LayoutBuilder(
        builder: (context, box) {
          if (donut &&
              box.maxWidth >= 420 &&
              MediaQuery.textScalerOf(context).scale(14) <= 17) {
            final entries = data.entries.where((e) => e.value > 0).toList();
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: KiteSpace.lg),
              child: KiteDonut(
                centerLabel: 'câu hỏi',
                centerValue: number(sum),
                size: 152,
                slices: [
                  for (var i = 0; i < entries.length; i++)
                    KiteSlice(
                      label: labels[entries[i].key] ?? entries[i].key,
                      value: entries[i].value.toDouble(),
                      color: colors[i % colors.length],
                    ),
                ],
              ),
            );
          }
          final max = data.values.fold<num>(0, (a, b) => a > b ? a : b);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final e in data.entries)
                if (box.maxWidth < 360 ||
                    MediaQuery.textScalerOf(context).scale(14) > 21 ||
                    e.value == 0)
                  fact(labels[e.key] ?? e.key, number(e.value))
                else
                  Semantics(
                    label: '${labels[e.key] ?? e.key}: ${number(e.value)}',
                    child: KiteBarRow(
                      label: labels[e.key] ?? e.key,
                      value: e.value.toDouble(),
                      max: max.toDouble(),
                      display: number(e.value),
                    ),
                  ),
            ],
          );
        },
      );
    }

    Widget activity(String key, String title, IconData icon, String empty) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: c.mutedForeground),
                const SizedBox(width: KiteSpace.sm),
                Expanded(child: Text(title, style: t.small)),
                const SizedBox(width: KiteSpace.sm),
                KiteBadge(number(total(key))),
              ],
            ),
            const SizedBox(height: KiteSpace.md),
            states(key, empty),
            if (key == 'ai_jobs') ...[
              const SizedBox(height: KiteSpace.sm),
              fact(
                'Thời gian trung bình',
                metric('ai_average_duration_seconds') == null
                    ? 'Chưa có dữ liệu'
                    : '${number(metric('ai_average_duration_seconds'))} giây',
              ),
            ],
          ],
        );
    final observedRaw = r['observed_at']?.toString();
    final observed = DateTime.tryParse(observedRaw ?? '')?.toUtc();
    String two(int value) => value.toString().padLeft(2, '0');
    final observedText = observed == null
        ? observedRaw ?? 'Chưa có thời điểm cập nhật'
        : '${two(observed.hour)}:${two(observed.minute)} · ${two(observed.day)}/${two(observed.month)}/${observed.year} UTC';
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: KiteSpace.xl),
        child: Wrap(
          spacing: KiteSpace.sm,
          runSpacing: KiteSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(LucideIcons.clock, size: 14, color: c.mutedForeground),
            Text(
              'Cập nhật: $observedText',
              style: t.muted.copyWith(fontSize: 12),
            ),
          ],
        ),
      ),
      AdminStatGrid(
        items: [
          AdminStatItem(
            label: 'Tài khoản',
            value: number(metric('accounts')),
            footnote: '${number(metric('locked_accounts'))} tài khoản khóa',
          ),
          AdminStatItem(
            label: 'Phiên đánh giá',
            value: number(total('assessments')),
            footnote:
                '${number(stateCount('assessments', 'COMPLETED'))} phiên hoàn thành',
          ),
          AdminStatItem(
            label: 'Ngân hàng câu hỏi',
            value: number(total('questions')),
            footnote:
                '${number(stateCount('questions', 'APPROVED'))} câu đã duyệt',
          ),
          AdminStatItem(
            label: 'Tác vụ AI',
            value: number(total('ai_jobs')),
            footnote:
                '${number(stateCount('ai_jobs', 'RUNNING'))} tác vụ đang chạy',
          ),
        ],
      ),
      LayoutBuilder(
        builder: (context, box) {
          final questions = KiteCard(
            title: 'Trạng thái câu hỏi',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Phân bố nội dung trong ngân hàng câu hỏi.',
                  style: t.muted,
                ),
                states(
                  'questions',
                  'Chưa có câu hỏi trong ngân hàng.',
                  donut: true,
                ),
                if (canReview) ...[
                  const KiteSeparator(),
                  const SizedBox(height: KiteSpace.md),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AdminButton(
                      'Xem ngân hàng câu hỏi',
                      secondary: true,
                      leading: const Icon(LucideIcons.arrowUpRight, size: 14),
                      onPressed: () => context.go('/questions'),
                    ),
                  ),
                ],
              ],
            ),
          );
          final tasks = KiteCard(
            key: const ValueKey('dashboard-attention'),
            title: 'Cần xử lý',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Các mục đang chờ được xem xét.', style: t.muted),
                const SizedBox(height: KiteSpace.sm),
                fact(
                  'Câu hỏi chờ duyệt',
                  number(stateCount('questions', 'IN_REVIEW')),
                  prominent: true,
                ),
                const KiteSeparator(),
                fact(
                  'Phản ánh đang mở',
                  number(metric('open_reports')),
                  prominent: true,
                ),
                const KiteSeparator(),
                fact(
                  'Tác vụ AI quá hạn',
                  number(metric('expired_ai_jobs')),
                  prominent: true,
                ),
                const SizedBox(height: KiteSpace.md),
                Wrap(
                  spacing: KiteSpace.sm,
                  runSpacing: KiteSpace.sm,
                  children: [
                    if (canReview) ...[
                      AdminButton(
                        'Kiểm duyệt',
                        leading: const Icon(LucideIcons.listChecks, size: 14),
                        onPressed: () => context.go('/reviews'),
                      ),
                      AdminButton(
                        'Phản ánh',
                        secondary: true,
                        leading: const Icon(LucideIcons.flag, size: 14),
                        onPressed: () => context.go('/reports'),
                      ),
                    ],
                    AdminButton(
                      'Cấu hình AI',
                      secondary: true,
                      leading: const Icon(
                        LucideIcons.slidersHorizontal,
                        size: 14,
                      ),
                      onPressed: () => context.go('/settings/ai'),
                    ),
                  ],
                ),
              ],
            ),
          );
          if (box.maxWidth < 960 ||
              MediaQuery.textScalerOf(context).scale(14) > 18) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                questions,
                const SizedBox(height: KiteSpace.lg),
                tasks,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: questions),
              const SizedBox(width: KiteSpace.lg),
              Expanded(flex: 4, child: tasks),
            ],
          );
        },
      ),
      const SizedBox(height: KiteSpace.lg),
      KiteCard(
        title: 'Hoạt động hệ thống',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Số liệu theo trạng thái hiện tại.', style: t.muted),
            const SizedBox(height: KiteSpace.xl),
            LayoutBuilder(
              builder: (context, box) {
                final sections = [
                  activity(
                    'assessments',
                    'Phiên đánh giá',
                    LucideIcons.clipboardCheck,
                    'Chưa có phiên đánh giá.',
                  ),
                  activity(
                    'sources',
                    'Nguồn tri thức',
                    LucideIcons.bookOpen,
                    'Chưa có nguồn tri thức.',
                  ),
                  activity(
                    'ai_jobs',
                    'Hoạt động AI',
                    LucideIcons.sparkles,
                    'Chưa có tác vụ AI.',
                  ),
                ];
                if (box.maxWidth < 960 ||
                    MediaQuery.textScalerOf(context).scale(14) > 18) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < sections.length; i++) ...[
                        if (i > 0) ...[
                          const SizedBox(height: KiteSpace.md),
                          const KiteSeparator(),
                          const SizedBox(height: KiteSpace.lg),
                        ],
                        sections[i],
                      ],
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < sections.length; i++) ...[
                      if (i > 0) const SizedBox(width: KiteSpace.xl),
                      Expanded(child: sections[i]),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
      const SizedBox(height: KiteSpace.lg),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.info, size: 14, color: c.mutedForeground),
          const SizedBox(width: KiteSpace.sm),
          Expanded(
            child: Text(
              'Chưa có số liệu chi phí thực tế đáng tin cậy. Hạn mức đã giữ chỗ không phải số tiền đã chi.',
              style: t.muted.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _buildRowCard(
    BuildContext context,
    Map<String, dynamic> row, {
    bool readOnly = false,
  }) {
    final badgeValue =
        (row['status'] ?? row['account_status'] ?? row['outcome'])?.toString();
    final entries = [
      for (final e in row.entries)
        if (consoleFields.containsKey(e.key) &&
            e.value != null &&
            !(widget.section == 'accounts' && e.key == 'display_name'))
          e,
    ];
    final rowActions = readOnly
        ? <AdminButton>[]
        : [
            if (widget.section == 'accounts')
              AdminButton(
                'Xem chi tiết',
                secondary: true,
                leading: const Icon(LucideIcons.eye, size: 14),
                onPressed: () => _openAccountDetails(row),
              ),
            ...actions(row),
          ];
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.section == 'accounts') ...[
          _accountIdentity(row),
          const SizedBox(height: AdminSpacing.md),
        ],
        if (badgeValue != null) ...[
          Wrap(
            spacing: AdminSpacing.sm,
            runSpacing: AdminSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AdminStatusBadge(
                _filterLabels[badgeValue] ?? badgeValue,
                tone: _statusTone(badgeValue),
              ),
            ],
          ),
          const SizedBox(height: AdminSpacing.md),
        ],
        for (var i = 0; i < entries.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: widget.section == 'accounts' && entries[i].key == 'roles'
                ? _accountRoles(row)
                : Text(
                    '${consoleFields[entries[i].key]}: ${entries[i].key == 'updated_at' ? _accountDate(entries[i].value) : format(entries[i].value, field: entries[i].key)}',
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
    );
    return readOnly ? content : Paper(child: content);
  }

  List<AdminButton> actions(
    Map<String, dynamic> row,
  ) => switch (widget.section) {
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
          'Thay đổi quyền truy cập của tài khoản này? Máy chủ sẽ bảo đảm hệ thống vẫn còn ít nhất một quản trị viên.',
        ),
      ),
      for (final role in ['learner', 'expert', 'admin'])
        AdminButton(
          '${(row['roles'] as List).contains(role) ? 'Thu hồi' : 'Cấp'} quyền ${_roleLabels[role] ?? role}',
          leading: Icon(
            (row['roles'] as List).contains(role)
                ? LucideIcons.shieldMinus
                : LucideIcons.shieldPlus,
            size: 14,
          ),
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
            'Xác nhận thay đổi quyền ${_roleLabels[role] ?? role}? Quyền quản trị không tự bao gồm quyền chuyên gia.',
          ),
        ),
    ],
    'reports' => [
      AdminButton(
        'Xem câu hỏi',
        secondary: true,
        compact: true,
        leading: const Icon(LucideIcons.eye, size: 14),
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

const _roleLabels = {
  'learner': 'người học',
  'expert': 'chuyên gia nội dung',
  'admin': 'quản trị viên',
};

String format(dynamic v, {String? field}) => field == 'roles' && v is List
    ? v.map((role) => _roleLabels[role] ?? role).join(', ')
    : ['status', 'account_status', 'outcome'].contains(field) && v is String
    ? _filterLabels[v] ?? v
    : v == null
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
          AdminDropdown(
            'Trạng thái: ${_filterLabels[status] ?? status}',
            value: status,
            choices: const {
              'IN_REVIEW': 'Đang xem xét',
              'RESOLVED': 'Đã xử lý',
              'REJECTED': 'Từ chối',
            },
            onChanged: (s) => setState(() => status = s),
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
