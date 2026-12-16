import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/admin_widgets.dart';
import '../../auth/account_provider.dart';
import '../../content/content_providers.dart';
import '../../content/domain/content_models.dart';
import '../domain/question_models.dart';
import '../question_providers.dart';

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
    Future<void> choose(
      String title,
      Map<String, String> values,
      void Function(String) apply,
    ) async {
      final result = await chooseValue(context, title, {
        '': 'Tất cả',
        ...values,
      });
      if (result != null && mounted) change(() => apply(result));
    }

    return AdminPage(
      eyebrow: widget.reviewQueue
          ? 'ITERPREP · KIỂM DUYỆT'
          : 'ITERPREP · NGÂN HÀNG CÂU HỎI',
      title: widget.reviewQueue ? 'Kiểm duyệt' : 'Ngân hàng câu hỏi',
      subtitle: widget.reviewQueue
          ? 'Xem nội dung, nguồn và họ câu hỏi trước khi quyết định.'
          : 'Quản lý bản nháp và phiên bản. Duyệt nội dung không tự hiệu chuẩn tham số.',
      actions: [
        if (ref.watch(adminAccountProvider).asData?.value?.canPublish == true)
          AdminButton(
            'Soạn câu hỏi',
            onPressed: () => context.go('/questions/new'),
          ),
        AdminButton(
          'Tải lại',
          secondary: true,
          onPressed: () => ref.invalidate(questionPageProvider(filters)),
        ),
      ],
      children: [
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabeledField('Tìm trong câu hỏi', controller: search),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  AdminButton(
                    'Tìm kiếm',
                    onPressed: () => change(() => query = search.text.trim()),
                  ),
                  AdminButton(
                    'Kỹ năng: ${skills.where((s) => s.id == skill).firstOrNull?.name ?? 'Tất cả'}',
                    secondary: true,
                    onPressed: () => choose('Lọc kỹ năng', {
                      for (final s in skills) s.id: s.name,
                    }, (v) => skill = v),
                  ),
                  AdminButton(
                    'Công nghệ: ${techs.where((t) => t.code == technology).firstOrNull?.name ?? 'Tất cả'}',
                    secondary: true,
                    onPressed: () => choose('Lọc công nghệ', {
                      for (final t in techs) t.code: t.name,
                    }, (v) => technology = v),
                  ),
                  AdminButton(
                    'Cấp độ: ${levelLabels[level] ?? 'Tất cả'}',
                    secondary: true,
                    onPressed: () =>
                        choose('Lọc cấp độ', levelLabels, (v) => level = v),
                  ),
                  if (!widget.reviewQueue)
                    AdminButton(
                      'Trạng thái: ${questionStatuses[status] ?? 'Tất cả'}',
                      secondary: true,
                      onPressed: () => choose(
                        'Lọc trạng thái',
                        questionStatuses,
                        (v) => status = v,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        ...data.when(
          loading: () => [const Text('Đang tải câu hỏi…')],
          error: (e, s) => [
            FeedbackPanel(
              errorMessage(e),
              onRetry: () => ref.invalidate(questionPageProvider(filters)),
            ),
          ],
          data: (page) => [
            if (page.items.isEmpty)
              const FeedbackPanel('Chưa có câu hỏi phù hợp với bộ lọc.'),
            for (final item in page.items)
              Paper(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.skillName} · ${levelLabels[item.level]} · v${item.version}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      item.stem,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${questionStatuses[item.retired ? 'RETIRED' : item.status]} · ${item.scope == 'RESEARCH' ? 'Dữ liệu nghiên cứu' : 'Nội dung vận hành'}',
                    ),
                    const SizedBox(height: 12),
                    AdminButton(
                      'Xem câu hỏi',
                      secondary: true,
                      onPressed: () => context.go('/questions/${item.id}'),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 12,
              children: [
                AdminButton(
                  'Trang trước',
                  secondary: true,
                  onPressed: cursors.length > 1
                      ? () => setState(() => cursors.removeLast())
                      : null,
                ),
                AdminButton(
                  'Trang sau',
                  secondary: true,
                  onPressed: page.cursor == null
                      ? null
                      : () => setState(() => cursors.add(page.cursor)),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
