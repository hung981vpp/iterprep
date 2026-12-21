import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../../shared/widgets/admin_empty_state.dart';
import '../../auth/auth_providers.dart';
import '../ai_settings_providers.dart';
import '../domain/ai_forms.dart';
import '../domain/ai_models.dart';
import 'ai_editor_screen.dart';
import 'ai_widgets.dart';

class AiOverviewScreen extends ConsumerWidget {
  const AiOverviewScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // No reads at all for a current Expert/learner session.
    if (!ref.watch(aiAdminProvider)) {
      return const AiPageFrame(title: 'Quản lý AI', children: []);
    }
    final current = ref.watch(aiObservationProvider(('current', null)));
    final ready = ref.watch(aiObservationProvider(('readiness', null)));
    final policies = ref.watch(aiObservationProvider(('policies', null)));
    return AiPageFrame(
      title: 'Nhà cung cấp AI',
      actions: [
        AiButton(
          'Tải lại',
          onPressed: () => ref.invalidate(aiObservationProvider),
        ),
        AiButton(
          'Thêm dịch vụ tạo nội dung',
          primary: true,
          onPressed: () =>
              context.go('/settings/ai/providers/new?purpose=GENERATION'),
        ),
        AiButton(
          'Thêm dịch vụ tìm kiếm',
          onPressed: () =>
              context.go('/settings/ai/providers/new?purpose=EMBEDDING'),
        ),
      ],
      children: [
        AiAsync(
          current,
          retry: () => ref.invalidate(aiObservationProvider(('current', null))),
          data: (c) => AiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AdminSectionHeader(
                  kicker: 'VẬN HÀNH HIỆN TẠI',
                  title: 'Cấu hình vận hành hiện tại',
                ),
                if (c.current case final config?) ...[
                  AiStatus(config.status),
                  const SizedBox(height: AdminSpacing.sm),
                  AiMeta(
                    'Phiên bản',
                    'v${config.number('version')} · ${config.id}',
                  ),
                  AiMeta('Quy ước kết nối AI', config.text('ai_contract')),
                  const SizedBox(height: AdminSpacing.md),
                  AiButton(
                    'Xem cấu hình',
                    onPressed: () =>
                        context.go('/settings/ai/configs/${config.id}'),
                  ),
                ] else
                  Text(
                    'Chưa có cấu hình đang hoạt động. Hệ thống không tự chọn nhà cung cấp.',
                    style: AdminTypography.body(context),
                  ),
                if (ready.asData?.value case final r?)
                  if (!c.sameEpoch(r)) ...[
                    const SizedBox(height: AdminSpacing.md),
                    const FeedbackPanel(
                      'Thông tin được tải ở các thời điểm khác nhau nên chưa thể kết luận hệ thống sẵn sàng. Hãy tải lại trước khi kiểm tra cấu hình.',
                      tone: AdminNoticeTone.warning,
                    ),
                  ],
              ],
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final cards = [
              for (final purpose in ['GENERATION', 'EMBEDDING'])
                AiCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AdminColors.resolve(context, AdminColors.tint),
                          borderRadius: BorderRadius.circular(AdminRadius.sm),
                        ),
                        child: Icon(
                          purpose == 'GENERATION'
                              ? LucideIcons.sparkles
                              : LucideIcons.layers,
                          size: 19,
                          color: AiColors.accent(context),
                        ),
                      ),
                      const SizedBox(height: AdminSpacing.md),
                      Text(
                        aiLabel(purpose),
                        style: AdminTypography.cardTitle(context),
                      ),
                      const SizedBox(height: AdminSpacing.xs),
                      Text(
                        purpose == 'GENERATION'
                            ? 'Tạo nội dung qua Responses hoặc Chat. Mô hình, giao thức và khóa truy cập được cấu hình riêng.'
                            : 'Biểu diễn văn bản để tìm kiếm. Không gian dữ liệu, số chiều và tập tài liệu được quản lý theo phiên bản; không tự dùng lại khóa.',
                        style: AdminTypography.caption(context)
                            .copyWith(fontSize: 13.5),
                      ),
                      const SizedBox(height: AdminSpacing.md),
                      AiMeta(
                        'Phiên bản đang sử dụng',
                        '${((current.asData?.value.current?.fields['provider_refs'] as Map?)?[purpose.toLowerCase()] as Map?)?['id'] ?? 'Máy chủ chưa gắn dịch vụ'}',
                      ),
                      const SizedBox(height: AdminSpacing.md),
                      AiButton(
                        'Quản lý ${aiLabel(purpose)}',
                        onPressed: () => context.go(
                          '/settings/ai/providers?purpose=$purpose',
                        ),
                      ),
                    ],
                  ),
                ),
            ];
            return box.maxWidth < 720
                ? Column(children: cards)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: cards[0]),
                      const SizedBox(width: AdminSpacing.lg),
                      Expanded(child: cards[1]),
                    ],
                  );
          },
        ),
        AiAsync(
          ready,
          retry: () =>
              ref.invalidate(aiObservationProvider(('readiness', null))),
          data: (r) => AiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AdminSectionHeader(
                  kicker: 'CỔNG ĐIỀU KIỆN',
                  title: 'Điều kiện sử dụng và những mục còn thiếu',
                ),
                for (final blocker in r.blockers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '• ${aiLabel(blocker)}',
                      style: AdminTypography.body(context),
                    ),
                  ),
                for (final gate in r.gates)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AiStatus('${gate['status']}'),
                        Text(
                          '${aiLabel('${gate['name']}')}: ${aiLabel('${gate['reason']}')}',
                          style: AdminTypography.body(context),
                        ),
                      ],
                    ),
                  ),
                AiMeta('Đọc tại', r.readAt ?? ''),
              ],
            ),
          ),
        ),
        AiAsync(
          policies,
          retry: () =>
              ref.invalidate(aiObservationProvider(('policies', null))),
          data: (p) => AiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AdminSectionHeader(
                  kicker: 'QUY TẮC VẬN HÀNH',
                  title: 'Quy tắc do người vận hành quản lý',
                  subtitle: 'Chỉ xem tại đây. Danh sách cho phép, giấy phép sử dụng và ngân sách có chữ ký xác thực do người vận hành quản lý.',
                ),
                for (final e in p.policies.entries)
                  AiMeta(
                    aiLabel(e.key),
                    e.value == null
                        ? 'Chưa cấu hình'
                        : policySummary(e.value as Map),
                  ),
                const SizedBox(height: AdminSpacing.md),
                const AiNotice(
                  'Hiện chỉ xem được thông tin quy tắc và hạn mức đã giữ chỗ cho từng tác vụ. Chưa có dữ liệu về hạn mức còn lại, chi phí thực tế hoặc danh sách giấy phép.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String policySummary(Map p) {
  final r = p['ref'] as Map?;
  return '${aiLabel('${p['status']}')} · ${r == null ? aiLabel('${p['reason'] ?? 'UNKNOWN'}') : 'v${r['version']} / ${r['environment']} / ${r['id']} / ${r['sha256']}'}';
}

class AiListScreen extends ConsumerStatefulWidget {
  const AiListScreen({super.key, required this.resource, this.initialPurpose});
  final String resource;
  final String? initialPurpose;
  @override
  ConsumerState<AiListScreen> createState() => _AiListState();
}

class _AiListState extends ConsumerState<AiListScreen> {
  final cursors = <String?>[null];
  late String? purpose = widget.initialPurpose;
  String? status;

  void clearFilters() => setState(() {
    purpose = status = null;
    cursors
      ..clear()
      ..add(null);
  });

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(aiAdminProvider)) {
      return const AiPageFrame(title: 'Quản lý AI', children: []);
    }
    final q = (widget.resource, cursors.last, purpose, status);
    final page = ref.watch(aiPageProvider(q));
    final title = switch (widget.resource) {
      'providers' => 'Nhà cung cấp AI',
      'configs' => 'Lịch sử cấu hình vận hành',
      _ => 'Dữ liệu tìm kiếm',
    };
    return AiPageFrame(
      title: title,
      table: AiAsync(
        page,
        retry: () => ref.invalidate(aiPageProvider(q)),
        data: (p) => p.items.isEmpty ? _emptyState() : _table(context, p.items),
      ),
      footer: page.asData == null
          ? null
          : Row(
              children: [
                Expanded(
                  child: Text(
                    '${page.asData!.value.items.length} bản ghi trên trang này',
                    style: KiteText.of(context).muted,
                  ),
                ),
                _pagination(page.asData!.value),
              ],
            ),
      actions: [
        if (widget.resource == 'providers') ...[
          AdminDropdown(
            'Mục đích: ${purpose == null ? 'Tất cả' : aiLabel(purpose!)}',
            leading: const Icon(LucideIcons.listFilter, size: 14),
            value: purpose ?? '',
            choices: const {
              '': 'Tất cả',
              'GENERATION': 'Tạo nội dung',
              'EMBEDDING': 'Tìm kiếm ngữ nghĩa',
            },
            onChanged: (v) {
              setState(() {
                purpose = v.isEmpty ? null : v;
                cursors
                  ..clear()
                  ..add(null);
              });
            },
          ),
        ],
        if (widget.resource != 'indexes')
          AdminDropdown(
            'Trạng thái: ${status == null ? 'Tất cả' : aiLabel(status!)}',
            leading: const Icon(LucideIcons.listFilter, size: 14),
            value: status ?? '',
            choices: widget.resource == 'providers'
                ? const {
                    '': 'Tất cả',
                    'DRAFT': 'Bản nháp',
                    'VERIFIED': 'Đã xác minh',
                    'RETIRED': 'Ngừng dùng',
                    'REVOKED': 'Đã thu hồi',
                  }
                : const {
                    '': 'Tất cả',
                    'DRAFT': 'Bản nháp',
                    'ACTIVE': 'Đang áp dụng',
                    'RETIRED': 'Lịch sử',
                  },
            onChanged: (v) {
              setState(() {
                status = v.isEmpty ? null : v;
                cursors
                  ..clear()
                  ..add(null);
              });
            },
          ),
        if (purpose != null || status != null)
          AdminButton(
            'Xóa bộ lọc',
            secondary: true,
            leading: const Icon(LucideIcons.filterX, size: 14),
            onPressed: clearFilters,
          ),
        if (widget.resource == 'providers')
          AiButton(
            'Thêm nhà cung cấp',
            primary: true,
            onPressed: () => context.go(
              '/settings/ai/providers/new?purpose=${purpose ?? 'GENERATION'}',
            ),
          ),
        if (widget.resource == 'configs')
          AiButton(
            'Tạo bản nháp',
            primary: true,
            onPressed: () => context.go('/settings/ai/configs/new'),
          ),
        if (widget.resource == 'indexes')
          AiButton(
            'Xem trước dữ liệu tìm kiếm mới',
            primary: true,
            onPressed: () => context.go('/settings/ai/reindex'),
          ),
        AiButton(
          'Tải lại',
          onPressed: () {
            setState(() {
              cursors
                ..clear()
                ..add(null);
            });
            ref.invalidate(aiPageProvider);
          },
        ),
      ],
      children: [
        AiAsync(
          page,
          retry: () => ref.invalidate(aiPageProvider(q)),
          data: (p) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (p.items.isEmpty) _emptyState(),
              for (final item in p.items)
                AiCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          AiStatus(item.status),
                          if (item.text('purpose').isNotEmpty)
                            AiStatus(item.text('purpose')),
                          if (item.text('evidence_class').isNotEmpty)
                            AiStatus(
                              widget.resource == 'jobs' &&
                                      item.text('result_code') ==
                                          'synthetic_contract_only'
                                  ? 'SYNTHETIC_CONTRACT'
                                  : item.text('evidence_class'),
                            ),
                        ],
                      ),
                      const SizedBox(height: AdminSpacing.md),
                      Text(
                        item.text('model').isNotEmpty
                            ? item.text('model')
                            : '${widget.resource == 'configs' ? 'Cấu hình' : 'Dữ liệu tìm kiếm'} v${item.number('version')}',
                        style: AdminTypography.cardTitle(context),
                      ),
                      AiMeta('Mã định danh', item.id),
                      if (widget.resource == 'providers')
                        AiMeta(
                          'Địa chỉ dịch vụ (HTTPS)',
                          item.text('base_url'),
                        ),
                      if (widget.resource == 'indexes') ...[
                        AiMeta(
                          'Không gian biểu diễn văn bản',
                          item.text('embedding_space_id'),
                        ),
                        AiMeta(
                          'Số đoạn tài liệu đã xử lý',
                          '${item.number('stored_count')} / ${item.number('expected_count')} chunk',
                        ),
                      ],
                      const SizedBox(height: AdminSpacing.md),
                      AiButton(
                        'Xem chi tiết',
                        onPressed: () => context.go(
                          '/settings/ai/${widget.resource}/${item.id}',
                        ),
                      ),
                    ],
                  ),
                ),
              _pagination(p),
            ],
          ),
        ),
      ],
    );
  }

  Widget _emptyState() => AdminEmptyState(
    title: purpose != null || status != null
        ? 'Không tìm thấy kết quả phù hợp'
        : 'Chưa có bản ghi phù hợp',
    description: purpose != null || status != null
        ? 'Thử đổi hoặc xóa bộ lọc để xem lại danh sách.'
        : 'Các bản ghi sẽ xuất hiện tại đây sau khi được tạo.',
    actionLabel: purpose != null || status != null ? 'Xóa bộ lọc' : null,
    onAction: purpose != null || status != null ? clearFilters : null,
  );

  Widget _pagination(AiPage page) => AdminPaginationBar(
    currentPage: cursors.length,
    canPrevious: cursors.length > 1,
    canNext: page.cursor != null,
    onPrevious: () => setState(() => cursors.removeLast()),
    onNext: () => setState(() => cursors.add(page.cursor)),
  );

  Widget _table(BuildContext context, List<AiRecord> items) {
    final columns = switch (widget.resource) {
      'providers' => {
        'model': 'Mô hình AI',
        'purpose': 'Mục đích',
        '_status': 'Trạng thái',
        'version': 'Phiên bản',
        'base_url': 'Địa chỉ dịch vụ',
      },
      'configs' => {
        'version': 'Phiên bản',
        'ai_contract': 'Hợp đồng AI',
        '_status': 'Trạng thái',
        'created_at': 'Thời điểm tạo',
      },
      _ => {
        'version': 'Phiên bản',
        'embedding_space_id': 'Không gian biểu diễn văn bản',
        'dimensions': 'Số chiều',
        '_coverage': 'Số đoạn tài liệu đã xử lý',
        '_status': 'Trạng thái',
      },
    };
    String value(AiRecord item, String key) => switch (key) {
      '_status' => item.status.isEmpty ? 'UNKNOWN' : item.status,
      '_coverage' =>
        item.fields.containsKey('stored_count') &&
                item.fields.containsKey('expected_count')
            ? '${item.number('stored_count')} / ${item.number('expected_count')} đoạn'
            : '—',
      'purpose' => aiLabel(item.text(key)),
      'version' => item.fields.containsKey(key) ? 'v${item.number(key)}' : '—',
      _ => item.text(key).isEmpty ? '—' : item.text(key),
    };
    return KiteDataTable(
      key: ValueKey((
        widget.resource,
        Object.hashAll(items.map((i) => i.fields.toString())),
      )),
      paginate: false,
      columns: [
        for (final c in columns.entries)
          TrinaColumn(
            title: c.value,
            field: c.key,
            width: c.key == 'base_url' || c.key == 'embedding_space_id'
                ? 320
                : 210,
            type: TrinaColumnType.text(),
            readOnly: true,
            enableSorting: false,
            enableColumnDrag: false,
            enableContextMenu: false,
            renderer: c.key == '_status'
                ? (cell) => Align(
                    alignment: Alignment.centerLeft,
                    child: AiStatus(cell.cell.value.toString()),
                  )
                : null,
          ),
      ],
      rows: [
        for (final item in items)
          TrinaRow(
            cells: {
              for (final key in columns.keys)
                key: TrinaCell(value: value(item, key)),
            },
          ),
      ],
      rowActionIcon: LucideIcons.eye,
      rowActionTooltip: 'Xem chi tiết',
      onRowTap: (index) =>
          context.go('/settings/ai/${widget.resource}/${items[index].id}'),
    );
  }
}

class AiDetailScreen extends ConsumerWidget {
  const AiDetailScreen({super.key, required this.resource, required this.id});
  final String resource, id;

  void editor(
    BuildContext context,
    String mode,
    AiRecord record, {
    bool parent = false,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: AdminColors.resolve(context, AdminColors.background),
        body: SafeArea(
          child: AiEditorScreen(
            mode: mode,
            target: parent ? null : record,
            parent: parent ? record : null,
            purpose: record.text('purpose'),
          ),
        ),
      ),
    ),
  );

  Future<void> sensitive(
    BuildContext context,
    WidgetRef ref,
    AiRecord record,
    String action,
  ) async {
    final actor = ref.read(adminUserIdProvider);
    final session = ref.read(adminSessionProvider);
    final repository = ref.read(aiSettingsRepositoryProvider);
    final group = action == 'revoke' ? 'credentials' : resource;
    final target = action == 'revoke' ? record.text('credential_id') : id;
    final impact = await ref
        .read(aiCommandsProvider.notifier)
        .run((r) => r.impact(group, target, action.toUpperCase()));
    if (impact == null || !context.mounted) return;
    final label = action == 'retire'
        ? 'Ngừng dùng dịch vụ AI'
        : action == 'revoke'
        ? 'Thu hồi khóa truy cập'
        : action == 'activate'
        ? 'Kích hoạt khi đủ điều kiện'
        : 'Tạo bản nháp từ cấu hình trước';
    final confirmed = await confirmAction(
      context,
      label,
      'Phạm vi: ${record.text('data_scope').isEmpty ? 'Chưa xác định' : aiLabel(record.text('data_scope'))}. Có thể ảnh hưởng ${impact.counts['total']} bản ghi: ${impact.counts['learner_jobs']} tác vụ của người học, ${impact.counts['admin_jobs']} tác vụ quản trị, ${impact.counts['plans']} lộ trình. '
      '${action == 'retire'
          ? 'Dừng gửi yêu cầu mới; nội dung đã tạo trong lịch sử vẫn được giữ.'
          : action == 'revoke'
          ? 'Không thể khôi phục khóa đã thu hồi. Các bản ghi gắn với khóa này có thể không còn đủ điều kiện sử dụng.'
          : action == 'activate'
          ? 'Thay cấu hình đang hoạt động; tác vụ và lộ trình học cũ có thể cần khôi phục. Thử nghiệm mô phỏng chưa chứng minh dịch vụ thật hoạt động.'
          : 'Tạo bản nháp mới từ cấu hình gốc. Không khôi phục khóa đã thu hồi và không tự kích hoạt.'} '
      'Thông tin xem trước có thời hạn. Máy chủ sẽ kiểm tra lại tác động khi lưu.',
    );
    if (!confirmed ||
        !context.mounted ||
        actor != ref.read(adminUserIdProvider) ||
        !identical(session, ref.read(adminSessionProvider)) ||
        !identical(repository, ref.read(aiSettingsRepositoryProvider))) {
      return;
    }
    final result = await ref
        .read(aiCommandsProvider.notifier)
        .run(
          (r) => r.command(
            action,
            {
              'confirmation_token': impact.token,
              'acknowledged_maximum': impact.counts['total'],
              'reason': 'ADMIN_${action.toUpperCase()}_REVIEWED',
            },
            id: target,
            key: aiUuid(),
            impact: impact,
          ),
        );
    if (result != null && action == 'rollback' && context.mounted) {
      context.go('/settings/ai/configs/${result.id}');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(aiAdminProvider)) {
      return const AiPageFrame(title: 'Quản lý AI', children: []);
    }
    final detail = ref.watch(aiDetailProvider((resource, id)));
    final command = ref.watch(aiCommandsProvider);
    return AiPageFrame(
      title: switch (resource) {
        'providers' => 'Phiên bản dịch vụ AI',
        'configs' => 'Phiên bản vận hành',
        'indexes' => 'Tập tài liệu và nguồn gốc',
        'jobs' => 'Kết quả kiểm tra',
        _ => 'Tiến độ tạo dữ liệu tìm kiếm',
      },
      actions: [
        AiButton(
          'Cập nhật trạng thái',
          onPressed: () => ref.invalidate(aiDetailProvider((resource, id))),
        ),
      ],
      children: [
        if (command.error case final e?)
          AdminToastNotice(e, tone: AdminNoticeTone.error),
        AiAsync(
          detail,
          retry: () => ref.invalidate(aiDetailProvider((resource, id))),
          data: (item) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AiCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        AiStatus(item.status),
                        if (item.text('purpose').isNotEmpty)
                          AiStatus(item.text('purpose')),
                        if (item.text('evidence_class').isNotEmpty)
                          AiStatus(
                            resource == 'jobs' &&
                                    item.text('result_code') ==
                                        'synthetic_contract_only'
                                ? 'SYNTHETIC_CONTRACT'
                                : item.text('evidence_class'),
                          ),
                      ],
                    ),
                    const SizedBox(height: AdminSpacing.md),
                    if (item.text('model').isNotEmpty)
                      Text(
                        item.text('model'),
                        style: AdminTypography.section(context),
                      ),
                    AiMeta('Mã định danh', item.id),
                    if (resource == 'providers') ...[
                      AiMeta('Địa chỉ dịch vụ', item.text('base_url')),
                      AiMeta(
                        'Giao thức và cấu hình kết nối',
                        '${item.text('adapter')} / ${item.text('profile')}',
                      ),
                      AiMeta(
                        'Khóa truy cập',
                        '******** · ${aiLabel(item.text('credential_state'))}',
                      ),
                      AiMeta('Mã khóa truy cập', item.text('credential_id')),
                      AiMeta(
                        'Nhóm phiên bản dịch vụ AI',
                        item.text('provider_key'),
                      ),
                      AiMeta(
                        'Mã kiểm tra cấu hình',
                        item.text('config_fingerprint'),
                      ),
                      AiMeta(
                        'Khả năng hỗ trợ',
                        aiLabel(item.text('capabilities')),
                      ),
                      const SizedBox(height: AdminSpacing.sm),
                      Text(
                        'Chưa xác định không có nghĩa là đã đạt. Để xem kết quả kiểm tra, hãy tra cứu bằng mã tác vụ. Hiện chưa có bảng khả năng hỗ trợ và lịch sử kiểm tra theo từng nhà cung cấp. Kiểm tra mô phỏng không tự xác minh dịch vụ.',
                        style: AdminTypography.caption(context)
                            .copyWith(fontSize: 13.5),
                      ),
                    ],
                    if (resource == 'configs') ...[
                      AiMeta('Phiên bản', 'v${item.number('version')}'),
                      AiMeta('Quy ước kết nối AI', item.text('ai_contract')),
                      AiMeta('Mã kiểm tra cấu hình', item.text('fingerprint')),
                      AiMeta('Mã cấu hình gốc', item.text('source_config_id')),
                      for (final e
                          in (item.fields['provider_refs'] as Map? ?? {})
                              .entries)
                        AiMeta(
                          'Dịch vụ ${aiLabel(e.key.toString().toUpperCase())}',
                          '${(e.value as Map)['id']} / v${e.value['version']} / ${e.value['sha256']}',
                        ),
                      const SizedBox(height: AdminSpacing.md),
                      const AiNotice(
                        'Bản nháp gắn với đúng các phiên bản đã chọn. Đổi cấu hình có thể khiến tác vụ hoặc lộ trình cũ không dùng được, nhưng không tự ngừng nhà cung cấp. Khôi phục cấu hình sẽ tạo bản nháp mới và vẫn phải kiểm tra đủ điều kiện.',
                      ),
                      Wrap(
                        spacing: AdminSpacing.sm,
                        runSpacing: AdminSpacing.sm,
                        children: [
                          const AiButton('Chưa cho phép kích hoạt'),
                          AiButton(
                            'Xem tác động nếu kích hoạt',
                            onPressed: command.busy
                                ? null
                                : () async {
                                    final observed = await ref
                                        .read(aiCommandsProvider.notifier)
                                        .run(
                                          (r) => r.impact(
                                            'configs',
                                            id,
                                            'ACTIVATE',
                                          ),
                                        );
                                    if (observed != null && context.mounted) {
                                      final reduced =
                                          AdminMotion.resolve(context) ==
                                          Duration.zero;
                                      await showShadDialog<void>(
                                        context: context,
                                        animateIn: reduced ? const [] : null,
                                        animateOut: reduced ? const [] : null,
                                        builder: (c) => ShadDialog.alert(
                                          title: Text(
                                            'Tác động nếu kích hoạt — chỉ xem',
                                            style: AdminTypography.cardTitle(c),
                                          ),
                                          description: Padding(
                                            padding: const EdgeInsets.only(
                                              top: AdminSpacing.sm,
                                            ),
                                            child: Text(
                                              'Theo thông tin hiện tại, ${observed.counts['total']} bản ghi có thể bị ảnh hưởng. Chức năng kích hoạt vẫn bị khóa; xem thông tin này không thực hiện kích hoạt.',
                                              style: AdminTypography.body(c),
                                            ),
                                          ),
                                          actions: [
                                            AdminButton(
                                              'Đóng',
                                              secondary: true,
                                              onPressed: () => Navigator.pop(c),
                                            ),
                                          ],
                                        ),
                                      );
                                    }
                                  },
                          ),
                        ],
                      ),
                    ],
                    if (resource == 'indexes') ...[
                      AiMeta(
                        'Không gian biểu diễn văn bản',
                        item.text('embedding_space_id'),
                      ),
                      AiMeta(
                        'Số chiều dữ liệu',
                        '${item.number('dimensions')}',
                      ),
                      AiMeta(
                        'Số đoạn dự kiến / đã lưu',
                        '${item.number('expected_count')} / ${item.fields['stored_count'] ?? 'Chưa có thông tin chi tiết'}',
                      ),
                      AiMeta(
                        'Mã kiểm tra tập tài liệu (SHA-256)',
                        item.text('corpus_sha256'),
                      ),
                      AiMeta(
                        'Mã kiểm tra dữ liệu tìm kiếm (SHA-256)',
                        item.text('sha256'),
                      ),
                      AiMeta(
                        'Mã kiểm tra không gian dữ liệu (SHA-256)',
                        item.text('space_sha256'),
                      ),
                      AiMeta(
                        'Khả năng sử dụng',
                        item.flag('usable')
                            ? 'Dữ liệu tìm kiếm đủ điều kiện sử dụng. AI chưa được kích hoạt.'
                            : 'Chưa đủ điều kiện sử dụng hoặc bằng chứng nguồn gốc đã bị rút',
                      ),
                      AiMeta(
                        'Loại bằng chứng',
                        item.text('evidence_class').isEmpty
                            ? 'Chưa có kết quả build'
                            : aiLabel(item.text('evidence_class')),
                      ),
                    ],
                    if (resource == 'jobs' || resource == 'builds') ...[
                      AiMeta('Hạn hoàn thành', item.text('deadline_at')),
                      AiMeta(
                        'Kết quả xử lý',
                        aiLabel(
                          item.text('result_code').isEmpty
                              ? 'UNKNOWN'
                              : item.text('result_code'),
                        ),
                      ),
                      if (resource == 'jobs') ...[
                        AiMeta(
                          'Hạn mức đã giữ chỗ',
                          '${item.number('reserved_units')} · ${item.text('unit_definition_id')}',
                        ),
                        const SizedBox(height: AdminSpacing.sm),
                        Text(
                          'Hạn mức đã giữ chỗ không phải chi phí thực tế. Chưa có số liệu sử dụng không có nghĩa là đã dùng 0. Hiện chưa có báo cáo chi tiết về lượng token và khả năng hỗ trợ.',
                          style: AdminTypography.caption(context)
                              .copyWith(fontSize: 13.5),
                        ),
                      ],
                      if (resource == 'builds') ...[
                        AiMeta(
                          'Số lần gọi dịch vụ AI',
                          '${item.number('provider_calls')}',
                        ),
                        AiMeta(
                          'Mức sử dụng',
                          item.flag('usage_known')
                              ? 'Đã ghi nhận'
                              : 'Chưa xác định',
                        ),
                        const SizedBox(height: AdminSpacing.sm),
                        AiButton(
                          'Xem dữ liệu tìm kiếm',
                          onPressed: () => context.go(
                            '/settings/ai/indexes/${item.text('index_id')}',
                          ),
                        ),
                      ],
                    ],
                    for (final blocker in [
                      ...item.strings('blockers'),
                      ...item.strings('activation_blockers'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '• ${aiLabel(blocker)}',
                          style: AdminTypography.body(context),
                        ),
                      ),
                    const SizedBox(height: AdminSpacing.lg),
                    Divider(
                      height: 1,
                      color: AdminColors.resolve(context, AdminColors.line),
                    ),
                    const SizedBox(height: AdminSpacing.lg),
                    Wrap(
                      spacing: AdminSpacing.sm,
                      runSpacing: AdminSpacing.sm,
                      children: [
                        if (resource == 'providers') ...[
                          AiButton(
                            'Xác minh bằng quyền đã được cấp',
                            onPressed: command.busy || item.status != 'DRAFT'
                                ? null
                                : () => editor(context, 'verify', item),
                          ),
                          AiButton(
                            'Tạo phiên bản hoặc đổi khóa',
                            onPressed: command.busy
                                ? null
                                : () => editor(
                                    context,
                                    'create-provider',
                                    item,
                                    parent: true,
                                  ),
                          ),
                          AiButton(
                            'Yêu cầu kiểm tra',
                            onPressed:
                                command.busy ||
                                    ['RETIRED', 'REVOKED'].contains(item.status)
                                ? null
                                : () => editor(context, 'test', item),
                          ),
                          AiButton(
                            'Ngừng dùng dịch vụ AI',
                            onPressed:
                                command.busy ||
                                    ['RETIRED', 'REVOKED'].contains(item.status)
                                ? null
                                : () => sensitive(context, ref, item, 'retire'),
                          ),
                          AiButton(
                            'Thu hồi khóa truy cập',
                            onPressed:
                                command.busy ||
                                    item.text('credential_state') == 'REVOKED'
                                ? null
                                : () => sensitive(context, ref, item, 'revoke'),
                          ),
                        ],
                        if (resource == 'configs') ...[
                          AiButton(
                            'Kích hoạt cấu hình',
                            onPressed:
                                item.status == 'DRAFT' &&
                                    item.flag('usable_for_v2') &&
                                    !command.busy
                                ? () =>
                                      sensitive(context, ref, item, 'activate')
                                : null,
                          ),
                          AiButton(
                            'Tạo bản nháp từ phiên bản này',
                            onPressed: command.busy
                                ? null
                                : () => editor(context, 'create-config', item),
                          ),
                          AiButton(
                            'Xem tác động khi khôi phục cấu hình',
                            onPressed: command.busy
                                ? null
                                : () =>
                                      sensitive(context, ref, item, 'rollback'),
                          ),
                        ],
                        if (resource == 'indexes') ...[
                          AiButton(
                            'Xem trước dữ liệu tìm kiếm mới',
                            onPressed: () => context.go('/settings/ai/reindex'),
                          ),
                          AiButton(
                            'Duyệt dữ liệu tìm kiếm',
                            onPressed: item.status == 'READY' && !command.busy
                                ? () => editor(context, 'validate-index', item)
                                : null,
                          ),
                          AiButton(
                            'Gắn vào cấu hình nháp',
                            onPressed:
                                item.status == 'AVAILABLE' &&
                                    item.flag('usable') &&
                                    !command.busy
                                ? () => editor(context, 'bind-index', item)
                                : null,
                          ),
                        ],
                        if (resource == 'jobs' &&
                            ['QUEUED', 'RUNNING'].contains(item.status))
                          AiButton(
                            'Hủy tác vụ',
                            onPressed: command.busy
                                ? null
                                : () async {
                                    final actor = ref.read(adminUserIdProvider);
                                    final session = ref.read(
                                      adminSessionProvider,
                                    );
                                    final repository = ref.read(
                                      aiSettingsRepositoryProvider,
                                    );
                                    final confirmed = await confirmAction(
                                      context,
                                      'Hủy tác vụ?',
                                      'Hạn mức đã giữ chỗ trước đây không được hoàn lại. Yêu cầu đã gửi tới dịch vụ bên ngoài có thể không hủy được.',
                                    );
                                    if (!confirmed ||
                                        !context.mounted ||
                                        !ref.read(aiAdminProvider) ||
                                        actor !=
                                            ref.read(adminUserIdProvider) ||
                                        !identical(
                                          session,
                                          ref.read(adminSessionProvider),
                                        ) ||
                                        !identical(
                                          repository,
                                          ref.read(
                                            aiSettingsRepositoryProvider,
                                          ),
                                        )) {
                                      return;
                                    }
                                    await ref
                                        .read(aiCommandsProvider.notifier)
                                        .run(
                                          (r) => r.command(
                                            'cancel-test',
                                            {'reason': 'ADMIN_CANCEL_TEST'},
                                            key: aiUuid(),
                                            id: id,
                                          ),
                                        );
                                  },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (resource == 'providers' || resource == 'configs')
                _ReadinessCard(resource: resource, id: id),
              if (resource == 'indexes') _SourceMemberships(id: id),
              if (resource == 'configs') _ConfigComparison(item: item),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReadinessCard extends ConsumerWidget {
  const _ReadinessCard({required this.resource, required this.id});
  final String resource, id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = (
      resource == 'providers' ? 'provider-readiness' : 'config-readiness',
      id,
    );
    return AiAsync(
      ref.watch(aiObservationProvider(q)),
      retry: () => ref.invalidate(aiObservationProvider(q)),
      data: (r) => AiCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AdminSectionHeader(
              kicker: 'TRẠNG THÁI SẴN SÀNG',
              title: 'Điều kiện sử dụng của phiên bản này',
            ),
            for (final b in r.blockers)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '• ${aiLabel(b)}',
                  style: AdminTypography.body(context),
                ),
              ),
            for (final g in r.gates)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AiStatus('${g['status']}'),
                    Text(
                      '${aiLabel('${g['name']}')}: ${aiLabel('${g['reason']}')}',
                      style: AdminTypography.body(context),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

final _sourcesProvider = FutureProvider.autoDispose
    .family<List<AiRecord>, String>(
      (ref, id) => ref.watch(aiSettingsRepositoryProvider).sources(id),
      retry: (n, e) => null,
    );

class _SourceMemberships extends ConsumerWidget {
  const _SourceMemberships({required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AiAsync(
    ref.watch(_sourcesProvider(id)),
    retry: () => ref.invalidate(_sourcesProvider(id)),
    data: (items) => AiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AdminSectionHeader(
            kicker: 'NGUỒN GỐC DỮ LIỆU',
            title: 'Các phiên bản tài liệu đã gắn cố định',
          ),
          for (final s in items) ...[
            AiMeta('Mã phiên bản tài liệu', s.text('source_version_id')),
            AiMeta('Mã kiểm tra nội dung', s.text('source_checksum')),
            AiMeta('Số đoạn dự kiến', '${s.number('expected_count')}'),
            Divider(
              height: 16,
              color: AdminColors.resolve(context, AdminColors.line),
            ),
          ],
          if (items.isEmpty)
            Text(
              'Máy chủ chưa trả về tài liệu nào đã gắn với phiên bản này.',
              style: AdminTypography.caption(context),
            ),
        ],
      ),
    ),
  );
}

class AiJobLookupScreen extends StatefulWidget {
  const AiJobLookupScreen({super.key});
  @override
  State<AiJobLookupScreen> createState() => _LookupState();
}

class _LookupState extends State<AiJobLookupScreen> {
  final id = TextEditingController();
  String? error;

  @override
  void dispose() {
    id.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AiPageFrame(
    title: 'Tra cứu tác vụ bằng mã',
    children: [
      const AiNotice(
        'Dùng mã được trả về sau khi gửi tác vụ để xem kết quả. Hiện chưa có danh sách lịch sử kiểm tra; danh sách trống không có nghĩa là chưa từng kiểm tra.',
      ),
      AiCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LabeledField(
              'Mã tác vụ',
              controller: id,
              placeholder: 'Nhập mã tác vụ được trả về sau khi gửi…',
            ),
            if (error != null)
              AdminToastNotice(error!, tone: AdminNoticeTone.error),
            Wrap(
              spacing: AdminSpacing.md,
              runSpacing: AdminSpacing.md,
              children: [
                for (final type in ['jobs', 'builds'])
                  AiButton(
                    type == 'jobs'
                        ? 'Xem tác vụ kiểm tra'
                        : 'Xem tác vụ tạo dữ liệu tìm kiếm',
                    primary: type == 'jobs',
                    onPressed: () {
                      try {
                        validateAiFields(
                          const [AiField('id', 'Mã tác vụ', type: 'uuid')],
                          {'id': id.text},
                        );
                        context.go('/settings/ai/$type/${id.text.trim()}');
                      } on FormatException catch (e) {
                        setState(() => error = e.message);
                      }
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

class _ConfigComparison extends ConsumerWidget {
  const _ConfigComparison({required this.item});
  final AiRecord item;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AiAsync(
    ref.watch(aiObservationProvider(('current', null))),
    retry: () => ref.invalidate(aiObservationProvider(('current', null))),
    data: (current) => AiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AdminSectionHeader(
            kicker: 'SO SÁNH QUAN SÁT',
            title: 'So với cấu hình hiện tại',
            subtitle: 'Đây chỉ là thông tin so sánh. Máy chủ sẽ kiểm tra lại tác động khi xác nhận; bản nháp chưa được kích hoạt.',
          ),
          AiMeta(
            'Hiện tại',
            current.current == null
                ? 'Chưa có ACTIVE'
                : 'v${current.current!.number('version')} / ${current.current!.id}',
          ),
          AiMeta('Đang xem', 'v${item.number('version')} / ${item.id}'),
          for (final purpose in ['generation', 'embedding'])
            AiMeta(
              purpose == 'generation'
                  ? 'Dịch vụ tạo nội dung (cũ → đang xem)'
                  : 'Dịch vụ xử lý văn bản (cũ → đang xem)',
              '${((current.current?.fields['provider_refs'] as Map?)?[purpose] as Map?)?['id'] ?? 'Chưa gắn'} → ${((item.fields['provider_refs'] as Map?)?[purpose] as Map?)?['id'] ?? 'Chưa gắn'}',
            ),
        ],
      ),
    ),
  );
}
