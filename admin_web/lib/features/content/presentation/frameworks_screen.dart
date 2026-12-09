import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
  @override
  Widget build(BuildContext context) {
    final data = ref.watch(frameworksProvider);
    return AdminPage(
      title: 'Khung năng lực',
      subtitle: 'Bản nháp → chuyên gia duyệt → công bố. Các phiên bản đã công bố được giữ nguyên.',
      actions: [
        AdminButton(
          'Tạo bản nháp',
          onPressed: () => context.go('/frameworks/new'),
        ),
        AdminButton(
          'Tải lại',
          secondary: true,
          onPressed: () => ref.invalidate(frameworksProvider),
        ),
      ],
      children: [
        Paper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Tìm vị trí hoặc công nghệ'),
              const SizedBox(height: 8),
              CupertinoTextField(
                placeholder: 'Nhập để tìm',
                padding: const EdgeInsets.all(14),
                onChanged: (v) => setState(() => query = v.toLowerCase()),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: AdminButton(
                  'Trạng thái: ${statusLabels[status] ?? 'Tất cả'}',
                  secondary: true,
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
          loading: () => [const Text('Đang tải khung năng lực…')],
          error: (e, _) => [
            FeedbackPanel(
              errorMessage(e),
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
              for (final f in filtered)
                Paper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.role,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${levelLabels[f.level]} · ${f.technologyName} · Phiên bản ${f.version}',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${statusLabels[f.status]} · ${f.skills.length} kỹ năng · Lần sửa ${f.revision}',
                      ),
                      const SizedBox(height: 16),
                      AdminButton(
                        'Mở khung',
                        secondary: true,
                        onPressed: () => context.go('/frameworks/${f.id}'),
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
