import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../../shared/widgets/admin_list_page.dart';
import '../../auth/account_provider.dart';
import '../../content/content_providers.dart';
import '../../content/domain/content_models.dart';
import '../../../shared/widgets/admin_empty_state.dart';
import '../domain/question_models.dart';
import '../question_providers.dart';

AdminStatusTone _questionTone(String status, {bool retired = false}) {
  if (retired) return AdminStatusTone.neutral;
  return switch (status) {
    'APPROVED' => AdminStatusTone.success,
    'IN_REVIEW' => AdminStatusTone.info,
    'DRAFT' => AdminStatusTone.accent,
    'REJECTED' => AdminStatusTone.error,
    _ => AdminStatusTone.neutral,
  };
}

class QuestionsScreen extends ConsumerStatefulWidget {
  const QuestionsScreen({super.key, this.reviewQueue = false});
  final bool reviewQueue;
  @override
  ConsumerState<QuestionsScreen> createState() => _QuestionsState();
}

class _QuestionsState extends ConsumerState<QuestionsScreen> {
  final search = TextEditingController();
  String query = '', status = '', skill = '', technology = '', level = '';
  final cursors = <String?>[null];

  bool get hasFilters =>
      query.isNotEmpty ||
      search.text.isNotEmpty ||
      skill.isNotEmpty ||
      technology.isNotEmpty ||
      level.isNotEmpty ||
      (!widget.reviewQueue && status.isNotEmpty);

  void clearFilters() {
    search.clear();
    change(() {
      query = status = skill = technology = level = '';
    });
  }

  Widget emptyState() => AdminEmptyState(
    title: hasFilters
        ? 'Không tìm thấy câu hỏi phù hợp'
        : widget.reviewQueue
        ? 'Chưa có câu hỏi chờ duyệt'
        : 'Chưa có câu hỏi',
    description: hasFilters
        ? 'Thử đổi từ khóa hoặc xóa bộ lọc để xem lại danh sách.'
        : widget.reviewQueue
        ? 'Các câu hỏi gửi kiểm duyệt sẽ xuất hiện tại đây.'
        : 'Câu hỏi được soạn và lưu sẽ xuất hiện tại đây.',
    actionLabel: hasFilters ? 'Xóa bộ lọc' : null,
    onAction: hasFilters ? clearFilters : null,
  );

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void change(VoidCallback update) => setState(() {
    update();
    cursors
      ..clear()
      ..add(null);
  });

  @override
  Widget build(BuildContext context) {
    final filters = (
      search: query,
      skill: skill.isEmpty ? null : skill,
      technology: technology.isEmpty ? null : technology,
      level: level.isEmpty ? null : level,
      status: widget.reviewQueue
          ? 'IN_REVIEW'
          : status.isEmpty
          ? null
          : status,
      cursor: cursors.last,
    );
    final data = ref.watch(questionPageProvider(filters));
    final skills =
        ref.watch(catalogProvider(CatalogKind.skill)).asData?.value ?? [];
    final techs =
        ref.watch(catalogProvider(CatalogKind.technology)).asData?.value ?? [];
    final actions = <Widget>[
      if (ref.watch(adminAccountProvider).asData?.value?.canPublish == true)
        AdminButton(
          'Soạn câu hỏi',
          leading: const Icon(LucideIcons.plus, size: 15),
          onPressed: () => context.go('/questions/new'),
        ),
      AdminButton(
        'Tải lại',
        secondary: true,
        leading: const Icon(LucideIcons.refreshCw, size: 15),
        onPressed: () => ref.invalidate(questionPageProvider(filters)),
      ),
    ];
    final filterButtons = <Widget>[
      if (hasFilters)
        AdminButton(
          'Xóa bộ lọc',
          secondary: true,
          leading: const Icon(LucideIcons.filterX, size: 14),
          onPressed: clearFilters,
        ),
      AdminButton(
        'Tìm kiếm',
        compact: true,
        leading: const Icon(LucideIcons.search, size: 14),
        onPressed: () => change(() => query = search.text.trim()),
      ),
      AdminDropdown(
        'Kỹ năng: ${skills.where((s) => s.id == skill).firstOrNull?.name ?? 'Tất cả'}',
        leading: const Icon(LucideIcons.listFilter, size: 14),
        value: skill,
        choices: {'': 'Tất cả', for (final s in skills) s.id: s.name},
        onChanged: (v) => change(() => skill = v),
      ),
      AdminDropdown(
        'Công nghệ: ${techs.where((t) => t.code == technology).firstOrNull?.name ?? 'Tất cả'}',
        leading: const Icon(LucideIcons.listFilter, size: 14),
        value: technology,
        choices: {'': 'Tất cả', for (final t in techs) t.code: t.name},
        onChanged: (v) => change(() => technology = v),
      ),
      AdminDropdown(
        'Cấp độ: ${levelLabels[level] ?? 'Tất cả'}',
        leading: const Icon(LucideIcons.listFilter, size: 14),
        value: level,
        choices: {'': 'Tất cả', ...levelLabels},
        onChanged: (v) => change(() => level = v),
      ),
      if (!widget.reviewQueue)
        AdminDropdown(
          'Trạng thái: ${questionStatuses[status] ?? 'Tất cả'}',
          leading: const Icon(LucideIcons.listFilter, size: 14),
          value: status,
          choices: {'': 'Tất cả', ...questionStatuses},
          onChanged: (v) => change(() => status = v),
        ),
    ];
    if (useAdminListTable(context)) {
      return AdminListPage(
        description: widget.reviewQueue
            ? 'Kiểm tra câu hỏi đang chờ duyệt và ghi lại quyết định chuyên gia.'
            : 'Tìm, biên soạn và quản lý các phiên bản câu hỏi.',
        helpTitle: widget.reviewQueue
            ? 'Hướng dẫn kiểm duyệt'
            : 'Hướng dẫn ngân hàng câu hỏi',
        helpSteps: widget.reviewQueue
            ? const [
                'Dùng các bộ lọc để tìm câu hỏi cần kiểm tra, rồi mở nội dung bằng biểu tượng mắt.',
                'Đối chiếu đề bài, đoạn code, đáp án, giải thích, nguồn và nhóm câu hỏi.',
                'Đánh giá chất lượng, ghi nhận xét và chọn Chấp nhận, Yêu cầu chỉnh sửa hoặc Từ chối trước khi lưu.',
              ]
            : const [
                'Nhập từ khóa và bấm Tìm kiếm; kết hợp bộ lọc kỹ năng, công nghệ, cấp độ và trạng thái.',
                'Bấm biểu tượng mắt trên dòng để xem đầy đủ câu hỏi, đáp án, giải thích, nguồn và lịch sử.',
                'Chọn Soạn câu hỏi để tạo bản nháp. Lưu bản nháp và gửi kiểm duyệt là hai thao tác riêng.',
              ],
        helpNotes: const [
          'Chỉ tài khoản có quyền chuyên gia được ghi quyết định kiểm duyệt.',
          'Duyệt nội dung không tự tạo thông số đánh giá hoặc cho phép dùng trong đánh giá năng lực chính thức.',
          'Câu hỏi chỉ dùng cho nghiên cứu không được đưa vào đánh giá năng lực chính thức.',
        ],
        toolbar: [
          SizedBox(
            width: 280,
            child: KiteInput(
              key: const ValueKey('question-list-search'),
              controller: search,
              semanticLabel: 'Tìm trong câu hỏi',
              placeholder: 'Tìm câu hỏi…',
              leading: const Icon(LucideIcons.search, size: 16),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => change(() => query = search.text.trim()),
            ),
          ),
          ...filterButtons,
          ...actions,
        ],
        footer: data.asData == null
            ? null
            : Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: KiteSpace.md,
                runSpacing: KiteSpace.sm,
                children: [
                  Text(
                    '${data.asData!.value.items.length} câu hỏi trên trang này',
                    style: KiteText.of(context).muted,
                  ),
                  _pagination(data.asData!.value),
                ],
              ),
        child: data.when(
          loading: () => const AdminSkeleton.table(label: 'Đang tải câu hỏi…'),
          error: (e, _) => FeedbackPanel(
            errorMessage(e),
            tone: AdminNoticeTone.error,
            onRetry: () => ref.invalidate(questionPageProvider(filters)),
          ),
          data: (page) =>
              page.items.isEmpty ? emptyState() : _table(context, page.items),
        ),
      );
    }
    return AdminPage(
      eyebrow: widget.reviewQueue
          ? 'CHUYÊN GIA NỘI DUNG · KIỂM DUYỆT'
          : 'CHUYÊN GIA NỘI DUNG · NGÂN HÀNG CÂU HỎI',
      title: widget.reviewQueue ? 'Kiểm duyệt' : 'Ngân hàng câu hỏi',
      subtitle: widget.reviewQueue
          ? 'Xem nội dung, nguồn và họ câu hỏi trước khi quyết định.'
          : 'Quản lý bản nháp và phiên bản. Duyệt nội dung không tự hiệu chuẩn tham số.',
      actions: actions,
      children: [
        Paper(
          padding: const EdgeInsets.all(AdminSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabeledField(
                'Tìm trong câu hỏi',
                controller: search,
                placeholder: 'Nhập nội dung câu hỏi hoặc từ khóa…',
                leading: Icon(
                  LucideIcons.search,
                  size: 16,
                  color: AdminColors.resolve(context, AdminColors.muted),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => change(() => query = search.text.trim()),
              ),
              Wrap(
                spacing: AdminSpacing.sm,
                runSpacing: AdminSpacing.sm,
                children: filterButtons,
              ),
            ],
          ),
        ),
        ...data.when(
          loading: () => [
            const AdminSkeleton.cards(label: 'Đang tải câu hỏi…'),
          ],
          error: (e, s) => [
            FeedbackPanel(
              errorMessage(e),
              tone: AdminNoticeTone.error,
              onRetry: () => ref.invalidate(questionPageProvider(filters)),
            ),
          ],
          data: (page) => [
            if (page.items.isEmpty) emptyState(),
            for (final item in page.items)
              Paper(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AdminSpacing.sm,
                      runSpacing: AdminSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${item.skillName} · ${levelLabels[item.level]} · v${item.version}',
                          style: AdminTypography.bodyStrong(context),
                        ),
                        AdminStatusBadge(
                          questionStatuses[item.retired
                                  ? 'RETIRED'
                                  : item.status] ??
                              item.status,
                          tone: _questionTone(
                            item.status,
                            retired: item.retired,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AdminSpacing.sm),
                    Text(
                      item.stem,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AdminTypography.body(context),
                    ),
                    const SizedBox(height: AdminSpacing.md),
                    Wrap(
                      spacing: AdminSpacing.md,
                      runSpacing: AdminSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${questionStatuses[item.retired ? 'RETIRED' : item.status]} · ${item.scope == 'RESEARCH' ? 'Dữ liệu nghiên cứu' : 'Nội dung vận hành'}',
                          style: AdminTypography.caption(context),
                        ),
                        AdminButton(
                          'Xem câu hỏi',
                          secondary: true,
                          compact: true,
                          leading: const Icon(LucideIcons.eye, size: 14),
                          onPressed: () => context.go('/questions/${item.id}'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            _pagination(page),
          ],
        ),
      ],
    );
  }

  Widget _pagination(QuestionPage page) => AdminPaginationBar(
    currentPage: cursors.length,
    previousLabel: 'Trang trước',
    nextLabel: 'Trang sau',
    canPrevious: cursors.length > 1,
    canNext: page.cursor != null,
    onPrevious: () => setState(() => cursors.removeLast()),
    onNext: () => setState(() => cursors.add(page.cursor)),
  );
  Widget _table(
    BuildContext context,
    List<QuestionItem> items,
  ) => KiteDataTable(
    key: ValueKey(items.map((q) => '${q.id}:${q.revision}').join('|')),
    paginate: false,
    columns: [
      for (final entry in const {
        'stem': 'Nội dung câu hỏi',
        'skill': 'Kỹ năng',
        'level': 'Cấp độ',
        'version': 'Phiên bản',
        'scope': 'Phạm vi',
        'status': 'Trạng thái',
      }.entries)
        TrinaColumn(
          title: entry.value,
          field: entry.key,
          width: entry.key == 'stem' ? 350 : 140,
          minWidth: entry.key == 'stem' ? 240 : 100,
          type: TrinaColumnType.text(),
          readOnly: true,
          enableSorting: false,
          enableColumnDrag: false,
          enableContextMenu: false,
        ),
    ],
    rows: [
      for (final item in items)
        TrinaRow(
          cells: {
            'stem': TrinaCell(value: item.stem),
            'skill': TrinaCell(value: item.skillName),
            'level': TrinaCell(value: levelLabels[item.level] ?? item.level),
            'version': TrinaCell(value: 'v${item.version} · r${item.revision}'),
            'scope': TrinaCell(
              value: item.scope == 'RESEARCH' ? 'Nghiên cứu' : 'Vận hành',
            ),
            'status': TrinaCell(
              value:
                  questionStatuses[item.retired ? 'RETIRED' : item.status] ??
                  item.status,
            ),
          },
        ),
    ],
    rowActionIcon: LucideIcons.eye,
    rowActionTooltip: 'Xem câu hỏi',
    onRowTap: (index) => context.go('/questions/${items[index].id}'),
  );
}
