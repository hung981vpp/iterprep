import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../assessment.dart';

class AssessmentScreen extends ConsumerWidget {
  const AssessmentScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(goalProvider);
    final readiness = ref.watch(readinessProvider);
    return AppPage(
      title: 'Biết mình\nđang ở đâu.',
      eyebrow: 'Đánh giá thích ứng',
      subtitle: 'Một hành trình bắt đầu từ việc hiểu đúng bản thân.',
      children: [
        if (goal == null) ...[
          const Notice(
            'Chọn mục tiêu nghề nghiệp để xác định phạm vi đánh giá.',
          ),
          const SizedBox(height: 24),
          ActionButton('Chọn mục tiêu', onPressed: () => context.push('/goal')),
        ] else ...[
          PaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  goal.role,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                MutedText('${goal.level} · ${goal.technology}'),
              ],
            ),
          ),
          const SizedBox(height: 20),
          readiness.when(
            loading: () => const Center(child: CupertinoActivityIndicator()),
            error: (error, stack) => const Notice(
              'Chưa kiểm tra được điều kiện đánh giá. Vui lòng thử lại.',
            ),
            data: (value) => Notice(
              value?.reason ?? 'Chưa có thông tin điều kiện đánh giá.',
            ),
          ),
          const SizedBox(height: 20),
          const ActionButton('Đánh giá chưa mở'),
          const SizedBox(height: 12),
          ActionButton(
            'Kiểm tra lại',
            secondary: true,
            onPressed: readiness.isLoading
                ? null
                : () => ref.invalidate(readinessProvider),
          ),
          const SizedBox(height: 12),
          ActionButton(
            'Đổi mục tiêu',
            secondary: true,
            onPressed: () => context.push('/goal'),
          ),
        ],
        const SectionTitle('Hồ sơ của bạn'),
        LinkRow(
          icon: CupertinoIcons.chart_bar_alt_fill,
          title: 'Xem hồ sơ năng lực',
          subtitle: 'Chưa có phiên đánh giá hoàn tất',
          onTap: () => context.push('/competency'),
        ),
      ],
    );
  }
}
