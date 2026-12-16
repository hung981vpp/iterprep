import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../career_providers.dart';

class GoalHistoryScreen extends ConsumerWidget {
  const GoalHistoryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(goalHistoryProvider);
    return AppPage(
      title: 'Những hướng đi\nđã chọn.',
      eyebrow: 'Mục tiêu đã lưu',
      back: true,
      children: [
        ...history.when(
          loading: () => [const Text('Đang tải mục tiêu…')],
          error: (e, _) => [
            Notice(e is ApiFailure ? e.message : 'Chưa tải được mục tiêu.'),
            ActionButton(
              'Thử lại',
              onPressed: () => ref.invalidate(goalHistoryProvider),
            ),
          ],
          data: (goals) => goals.isEmpty
              ? [
                  const Notice(
                    'Bạn chưa có mục tiêu nào được lưu trên máy chủ.',
                  ),
                ]
              : [
                  for (final goal in goals)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: PaperCard(
                        borderColor: goal.isCurrent ? AppColors.primary : null,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Kicker(
                              goal.isCurrent
                                  ? 'Mục tiêu hiện tại'
                                  : 'Đã từng chọn',
                            ),
                            const SizedBox(height: 10),
                            Text(
                              goal.role,
                              style: heading(18, context: context),
                            ),
                            const SizedBox(height: 8),
                            MutedText(
                              '${goal.level} · ${goal.technology} · v${goal.version}',
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
        ),
      ],
    );
  }
}
