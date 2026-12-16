import '../../auth/account_provider.dart';
import '../../auth/auth_providers.dart';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/admin_widgets.dart';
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
    return AdminPage(
      title: consoleTitles[widget.section]!,
      actions: [
        AdminButton(
          'Tải lại',
          secondary: true,
          onPressed: busy ? null : reload,
        ),
        if (widget.section == 'sources' && allowed)
          AdminButton(
            'Nhập nguồn có chỉ mục',
            onPressed: () => context.go('/sources/new'),
          ),
        if (widget.section == 'sources')
          AdminButton(
            'Chỉ mục và reindex · Admin',
            secondary: true,
            onPressed: () => context.go('/settings/ai/indexes'),
          ),
        if (widget.section == 'overview')
          AdminButton(
            'Lịch sử import',
            secondary: true,
            onPressed: () => context.go('/overview/imports'),
          ),
      ],
      children: [
        if (ref.watch(adminAccountProvider).isLoading)
          const Text('Đang kiểm tra quyền…')
        else if (!allowed)
          const Paper(
            child: FeedbackPanel(
              'Không có quyền. Admin và Chuyên gia nội dung là hai quyền độc lập.',
            ),
          )
        else ...[
          if (error != null) FeedbackPanel(error!),
          if (repository.pending != null)
            Paper(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Có thao tác chưa rõ kết quả. Không gửi thao tác mới.',
                  ),
                  AdminButton(
                    'Thử lại đúng yêu cầu',
                    busy: busy,
                    onPressed: () => run((r) => r.retry()),
                  ),
                ],
              ),
            ),
          if (widget.section == 'overview')
            ...ref
                .watch(consoleOverviewProvider)
                .when(
                  loading: () => [const Text('Đang tải…')],
                  error: (e, s) => [
                    Paper(
                      child: FeedbackPanel(errorMessage(e), onRetry: reload),
                    ),
                  ],
                  data: (r) => [
                    Text('Quan sát tại: ${r['observed_at']}'),
                    for (final entry in {
                      'accounts': 'Tài khoản',
                      'locked_accounts': 'Tài khoản khóa',
                      'assessments': 'Phiên đánh giá',
                      'questions': 'Ngân hàng câu hỏi',
                      'sources': 'Nguồn tri thức',
                      'ai_jobs': 'AI jobs',
                      'open_reports': 'Phản ánh mở',
                      'expired_ai_jobs': 'AI jobs quá hạn',
                      'ai_average_duration_seconds':
                          'Thời gian AI trung bình (giây)',
                    }.entries)
                      Paper(
                        child: Text('${entry.value}: ${format(r[entry.key])}'),
                      ),
                    const Paper(
                      child: Text(
                        'Chi phí thực tế: chưa có dữ liệu đáng tin cậy. Không suy ra chi phí từ reservation.',
                      ),
                    ),
                  ],
                )
          else ...[
            if (['accounts', 'sources', 'audit'].contains(widget.section))
              LabeledField(
                'Tìm kiếm',
                controller: searchController,
                onChanged: (_) {},
                maxLength: 160,
              ),
            if (['accounts', 'sources', 'audit'].contains(widget.section))
              AdminButton(
                'Áp dụng tìm kiếm',
                onPressed: () {
                  setState(() {
                    search = searchController.text;
                    after = null;
                    cursors.clear();
                  });
                },
              ),
            if (['accounts', 'sources', 'reports'].contains(widget.section))
              Wrap(
                spacing: 8,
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
                      _ => ['OPEN', 'IN_REVIEW', 'RESOLVED', 'REJECTED'],
                    },
                  ])
                    CupertinoButton(
                      onPressed: () {
                        setState(() {
                          status = value;
                          after = null;
                          cursors.clear();
                        });
                      },
                      child: Text(value ?? 'Tất cả'),
                    ),
                ],
              ),
            if (widget.section == 'imports')
              const Paper(
                child: Text(
                  'Nhập gói bằng importer của operator, dry-run mặc định. Không tải ngân hàng kèm đáp án qua Web. Bản ghi dưới đây không phải phê duyệt hay công bố.',
                ),
              ),
            ...ref
                .watch(consolePageProvider(query))
                .when(
                  loading: () => [const Text('Đang tải…')],
                  error: (e, s) => [
                    Paper(
                      child: FeedbackPanel(errorMessage(e), onRetry: reload),
                    ),
                  ],
                  data: (page) => [
                    if (page.items.isEmpty)
                      const Paper(child: Text('Chưa có dữ liệu phù hợp.')),
                    for (final row in page.items)
                      Paper(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final e in row.entries)
                              if (consoleFields.containsKey(e.key) &&
                                  e.value != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Text(
                                    '${consoleFields[e.key]}: ${format(e.value)}',
                                  ),
                                ),
                            ...actions(row),
                          ],
                        ),
                      ),
                    Wrap(
                      spacing: 12,
                      children: [
                        AdminButton(
                          'Trang trước',
                          secondary: true,
                          onPressed: cursors.isEmpty
                              ? null
                              : () {
                                  setState(() => after = cursors.removeLast());
                                },
                        ),
                        AdminButton(
                          'Trang tiếp',
                          secondary: true,
                          onPressed: page.next == null
                              ? null
                              : () {
                                  setState(() {
                                    cursors.add(after);
                                    after = page.next;
                                  });
                                },
                        ),
                      ],
                    ),
                  ],
                ),
          ],
        ],
      ],
    );
  }

  List<Widget> actions(Map<String, dynamic> row) => switch (widget.section) {
    'accounts' => [
      AdminButton(
        row['account_status'] == 'ACTIVE' ? 'Khóa tài khoản' : 'Mở khóa',
        busy: busy,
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
      Wrap(
        spacing: 8,
        children: [
          for (final role in ['learner', 'expert', 'admin'])
            AdminButton(
              '${(row['roles'] as List).contains(role) ? 'Thu hồi' : 'Cấp'} $role',
              secondary: true,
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
      ),
    ],
    'reports' => [
      AdminButton(
        'Xem câu hỏi',
        secondary: true,
        onPressed: () => context.go('/questions/${row['question_version_id']}'),
      ),
      if (['OPEN', 'IN_REVIEW'].contains(row['status']))
        AdminButton(
          'Xử lý phản ánh',
          busy: busy,
          onPressed: () async {
            final origin = ref.read(consoleRepositoryProvider);
            final session = ref.read(adminSessionProvider);
            final decision = await showCupertinoDialog<(String, String)>(
              context: context,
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
          busy: busy,
          onPressed: () async {
            final origin = ref.read(consoleRepositoryProvider);
            final session = ref.read(adminSessionProvider);
            if (await confirmAction(
                      context,
                      'Kích hoạt nguồn',
                      'Máy chủ sẽ kiểm tra manifest, nguồn gốc và chỉ mục trước khi kích hoạt.',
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
          busy: busy,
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
  Widget build(BuildContext context) => CupertinoAlertDialog(
    title: const Text('Quyết định chuyên gia'),
    content: Column(
      children: [
        for (final s in ['IN_REVIEW', 'RESOLVED', 'REJECTED'])
          CupertinoButton(
            onPressed: () => setState(() => status = s),
            child: Text('${status == s ? '✓ ' : ''}$s'),
          ),
        LabeledField(
          'Căn cứ và cách xử lý',
          controller: text,
          maxLines: 4,
          maxLength: 2000,
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
    actions: [
      CupertinoDialogAction(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      CupertinoDialogAction(
        onPressed: text.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, (status, text.text.trim())),
        child: const Text('Tiếp tục'),
      ),
    ],
  );
}
