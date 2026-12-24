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
  'imports': 'Theo dõi các lần người vận hành nhập gói câu hỏi. Nhập thành công chưa có nghĩa là nội dung được duyệt hoặc công bố.',
};

const _consoleHelpSteps = {
  'accounts': [
    'Tìm tài khoản theo tên hoặc mã, rồi chọn trạng thái để thu hẹp danh sách.',
    'Mở menu dấu ba chấm trên dòng để xem thông tin, khóa/mở khóa hoặc thay đổi từng quyền.',
    'Đọc nội dung xác nhận và kiểm tra đúng tài khoản trước khi đồng ý.',
  ],
  'reports': [
    'Lọc trạng thái để tìm phản ánh chưa được xử lý.',
    'Chọn Xem câu hỏi để đối chiếu đúng phiên bản mà người học đã phản ánh.',
    'Chọn Xử lý phản ánh, ghi rõ căn cứ và kết quả xử lý rồi xác nhận.',
  ],
  'sources': [
    'Tìm tài liệu theo tên hoặc mã và lọc theo trạng thái xử lý.',
    'Chọn Nhập nguồn có chỉ mục để thêm tài liệu có quyền sử dụng, phạm vi kiến thức và cấu hình đã được cấp.',
    'Theo dõi quá trình xử lý. Nguồn Sẵn sàng có thể được kích hoạt khi máy chủ xác nhận đủ điều kiện.',
  ],
  'audit': [
    'Nhập từ khóa hoặc mã liên quan để tìm thao tác cần đối chiếu.',
    'Xem chi tiết để kiểm tra người thực hiện, đối tượng, kết quả và thời điểm.',
    'Dùng Trang sau hoặc Trang trước để xem các phần khác của lịch sử.',
  ],
  'imports': [
    'Đối chiếu tên gói, phiên bản, số câu và mã kiểm tra nội dung với gói đã nhập.',
    'Mở chi tiết để kiểm tra kết quả nhập; tải lại để lấy thông tin mới nhất.',
  ],
};
const _consoleHelpNotes = {
  'accounts': [
    'Quyền quản trị viên không tự bao gồm quyền chuyên gia nội dung.',
    'Máy chủ ngăn thay đổi làm mất quản trị viên cuối cùng. Khóa tài khoản không xóa dữ liệu học tập.',
  ],
  'reports': [
    'Chỉ chuyên gia nội dung được ghi quyết định xử lý.',
    'Xử lý phản ánh không tự sửa câu hỏi, điểm hoặc lịch sử đánh giá.',
  ],
  'sources': [
    'Chỉ nhập tài liệu có quyền sử dụng. Tác vụ xử lý có thể sử dụng hạn mức AI và cần xác nhận trước khi gửi.',
    'Thu hồi nguồn sẽ loại nguồn khỏi truy xuất mới; lịch sử vẫn được giữ và lộ trình liên quan có thể cần khôi phục.',
  ],
  'audit': [
    'Nhật ký chỉ để xem và đối chiếu, không chỉnh sửa hoặc xóa từ trang này.',
  ],
  'imports': [
    'Nhập gói được thực hiện bằng công cụ của người vận hành, không tải ngân hàng kèm đáp án qua trang này.',
    'Nhập thành công không thay thế kiểm duyệt hoặc cho phép sử dụng câu hỏi trong đánh giá chính thức.',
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
          'Lịch sử import',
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
            placeholder: 'Nhập từ khóa, ID hoặc tiêu đề…',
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
              Wrap(spacing: KiteSpace.sm, children: pageActions),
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
        header: access == null ? notice : const [],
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
      'accounts' => ['display_name', 'roles', 'account_status', 'id'],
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
            title: consoleFields[field]!,
            field: field,
            width: field == fields.first ? 300 : 220,
            type: TrinaColumnType.text(),
            readOnly: true,
            enableSorting: false,
            enableColumnDrag: false,
            enableContextMenu: false,
            renderer: widget.section == 'accounts' && field == 'display_name'
                ? (cell) => _accountIdentity(rows[cell.rowIdx])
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
    Map<String, num>? counts(String key) {
      final raw = r[key];
      if (raw is! Map ||
          raw.values.any((v) => v is! num || !v.isFinite || v < 0)) {
        return null;
      }
      return {for (final e in raw.entries) e.key.toString(): e.value as num};
    }

    num? total(String key) => counts(key)?.values.fold<num>(0, (a, b) => a + b);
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
    // The same categorical palette as Kite's original dashboard, not a trend.
    const colors = [
      Color(0xFF0C6B62),
      Color(0xFF2A9D8F),
      Color(0xFFC08A19),
      Color(0xFF0663CE),
      Color(0xFFB03D0B),
    ];
    Widget fact(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: KiteSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: t.muted)),
          const SizedBox(width: KiteSpace.md),
          Text(
            value,
            style: t.small.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    Widget distribution(
      String key,
      String title, {
      bool donut = false,
      Widget? footer,
    }) {
      final data = counts(key);
      final sum = total(key);
      return KiteCard(
        title: title,
        trailing: sum == null ? null : KiteBadge('${number(sum)} bản ghi'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Builder(
              builder: (context) {
                if (data == null || data.isEmpty || sum == 0) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: KiteSpace.xxl,
                    ),
                    child: Column(
                      children: [
                        Icon(
                          LucideIcons.chartNoAxesCombined,
                          size: 28,
                          color: c.mutedForeground,
                        ),
                        const SizedBox(height: KiteSpace.md),
                        Text(
                          data == null
                              ? 'Chưa có số liệu từ máy chủ'
                              : 'Chưa có bản ghi',
                          style: t.muted,
                        ),
                      ],
                    ),
                  );
                }
                if (donut &&
                    MediaQuery.sizeOf(context).width >= 1280 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 17) {
                  final entries = data.entries
                      .where((e) => e.value > 0)
                      .toList();
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: KiteSpace.sm),
                    child: KiteDonut(
                      centerLabel: 'câu hỏi',
                      centerValue: number(sum),
                      size: 176,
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
                      if (MediaQuery.sizeOf(context).width < 640 ||
                          MediaQuery.textScalerOf(context).scale(14) > 21 ||
                          e.value == 0)
                        fact(labels[e.key] ?? e.key, number(e.value))
                      else
                        Semantics(
                          label:
                              '${labels[e.key] ?? e.key}: ${number(e.value)}',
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
            ),
            if (footer != null) ...[
              const SizedBox(height: KiteSpace.md),
              const KiteSeparator(),
              const SizedBox(height: KiteSpace.sm),
              footer,
            ],
          ],
        ),
      );
    }

    Widget pair(
      Widget left,
      Widget right, {
      int leftFlex = 1,
      int rightFlex = 1,
    }) => LayoutBuilder(
      builder: (context, box) =>
          box.maxWidth >= 900 &&
              MediaQuery.textScalerOf(context).scale(14) <= 21
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: leftFlex, child: left),
                  const SizedBox(width: KiteSpace.xl),
                  Expanded(flex: rightFlex, child: right),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                left,
                const SizedBox(height: KiteSpace.xl),
                right,
              ],
            ),
    );
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: KiteSpace.xl),
        child: Wrap(
          spacing: KiteSpace.md,
          runSpacing: KiteSpace.sm,
          children: [
            Icon(LucideIcons.clock, size: 15, color: c.mutedForeground),
            Text(
              'Cập nhật lúc: ${r['observed_at'] ?? 'Chưa có thời điểm'}',
              style: t.muted,
            ),
          ],
        ),
      ),
      AdminStatGrid(
        items: [
          AdminStatItem(
            label: 'Tài khoản',
            value: format(r['accounts']),
            footnote: '${format(r['locked_accounts'])} tài khoản khóa',
          ),
          AdminStatItem(
            label: 'Phiên đánh giá',
            value: number(total('assessments')),
            footnote: 'Theo trạng thái phiên',
          ),
          AdminStatItem(
            label: 'Ngân hàng câu hỏi',
            value: number(total('questions')),
            footnote: '${format(r['open_reports'])} phản ánh đang mở',
          ),
          AdminStatItem(
            label: 'Tác vụ AI',
            value: number(total('ai_jobs')),
            footnote: '${format(r['expired_ai_jobs'])} tác vụ quá hạn',
          ),
        ],
      ),
      const SizedBox(height: KiteSpace.sm),
      pair(
        distribution(
          'questions',
          'Ngân hàng câu hỏi',
          donut: true,
          footer: fact('Phản ánh cần xử lý', format(r['open_reports'])),
        ),
        distribution(
          'ai_jobs',
          'Hoạt động AI',
          footer: Column(
            children: [
              fact(
                'Thời gian trung bình',
                r['ai_average_duration_seconds'] == null
                    ? 'Chưa có dữ liệu'
                    : '${format(r['ai_average_duration_seconds'])} giây',
              ),
              fact('Tác vụ quá hạn', format(r['expired_ai_jobs'])),
            ],
          ),
        ),
        leftFlex: 5,
        rightFlex: 3,
      ),
      const SizedBox(height: KiteSpace.xl),
      pair(
        distribution('assessments', 'Phiên đánh giá'),
        distribution('sources', 'Nguồn tri thức'),
      ),
      const SizedBox(height: KiteSpace.xl),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.info, size: 15, color: c.mutedForeground),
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
    final rowActions = readOnly ? <AdminButton>[] : actions(row);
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
            child: Text(
              '${consoleFields[entries[i].key]}: ${format(entries[i].value, field: entries[i].key)}',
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
