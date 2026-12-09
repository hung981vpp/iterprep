import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../../career/career_providers.dart' show goalRefreshProvider;
import '../../../core/network/api_client.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(goalProvider);
    final sync = ref.watch(goalRefreshProvider);
    return AppPage(
      title: 'Hiểu mình hơn.\nTiến xa hơn.',
      eyebrow: 'Mỗi ngày, một bước tiến',
      subtitle: 'Chuẩn bị cho hành trình nghề nghiệp IT của bạn.',
      children: [
        if (sync.hasError) ...[
          Notice(
            sync.error is ApiFailure
                ? (sync.error as ApiFailure).message
                : 'Chưa tải được mục tiêu đã lưu.',
          ),
          const SizedBox(height: 12),
          ActionButton(
            'Tải lại mục tiêu',
            secondary: true,
            onPressed: () => ref.invalidate(goalRefreshProvider),
          ),
          const SizedBox(height: 16),
        ],
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.hero,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Kicker('Điểm đến của bạn', color: AppColors.cream),
              const SizedBox(height: 18),
              Text(
                goal?.role ?? 'Bạn muốn trở thành ai?',
                style: heading(26).copyWith(color: AppColors.cream),
              ),
              const SizedBox(height: 10),
              Text(
                goal == null
                    ? 'Bắt đầu bằng một mục tiêu nghề nghiệp.'
                    : '${goal.level} · ${goal.technology}',
                style: const TextStyle(color: AppColors.cream, fontSize: 14),
              ),
              const SizedBox(height: 24),
              CupertinoButton(
                color: AppColors.cream,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                onPressed: () =>
                    context.push(goal == null ? '/goal' : '/assessment'),
                child: Text(
                  goal == null
                      ? 'Chọn mục tiêu nghề nghiệp'
                      : 'Xem điều kiện đánh giá',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.hero,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: _Metric(
                label: 'Hồ sơ năng lực',
                value: '—',
                note: 'Chưa có đánh giá',
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: _Metric(
                label: 'Tiến độ ôn tập',
                value: '—',
                note: 'Chưa có dữ liệu',
              ),
            ),
          ],
        ),
        const SectionTitle('Một chút luyện tập hôm nay'),
        PaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Kicker('Không gian ôn tập'),
              const SizedBox(height: 12),
              Text('Từ kiến thức\nđến sự tự tin.', style: heading(24)),
              const SizedBox(height: 12),
              const MutedText(
                'Nơi bạn sẽ luyện tập theo kỹ năng, xem lời giải và nguồn tham khảo. Nội dung đang được chuẩn bị.',
              ),
              const SizedBox(height: 20),
              ActionButton(
                'Xem không gian ôn tập',
                secondary: true,
                onPressed: () => context.go('/learning'),
              ),
            ],
          ),
        ),
        const SectionTitle('Không gian của bạn'),
        LinkRow(
          icon: CupertinoIcons.scope,
          title: 'Mục tiêu nghề nghiệp',
          subtitle: goal == null
              ? 'Vị trí, cấp độ và công nghệ'
              : '${goal.role} · ${goal.level}',
          onTap: () => context.push('/goal'),
        ),
        const SizedBox(height: 12),
        LinkRow(
          icon: CupertinoIcons.chart_bar_alt_fill,
          title: 'Hồ sơ năng lực',
          subtitle: 'Biết mình đang ở đâu, khi có đủ bằng chứng',
          onTap: () => context.push('/competency'),
        ),
        const SizedBox(height: 24),
        const MutedText(
          'Khung năng lực được chuyên gia công bố trước khi chọn mục tiêu. Đánh giá năng lực và dịch vụ AI đang được chuẩn bị.',
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.note});
  final String label, value, note;
  @override
  Widget build(BuildContext context) => PaperCard(
    padding: 16,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 12),
        Text(value, style: heading(30)),
        const SizedBox(height: 4),
        Text(
          note,
          style: TextStyle(
            fontSize: 11,
            color: AppColors.resolve(context, AppColors.muted),
          ),
        ),
      ],
    ),
  );
}
