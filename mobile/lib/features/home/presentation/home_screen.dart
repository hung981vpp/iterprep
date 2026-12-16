import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../../../core/network/api_client.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(goalProvider);
    final sync = ref.watch(goalRefreshProvider);
    final userId = ref.watch(apiUserIdProvider);
    // Separate "the server confirmed nothing is saved" from "we could not ask".
    final failure = sync.error is ApiFailure ? sync.error as ApiFailure : null;
    final signedOut = userId == null || failure?.code == 'session_changed';
    final syncFailed = !signedOut && sync.hasError;
    final backendUnavailable =
        syncFailed && (failure == null || !failure.isDefinitiveRejection);
    final checking = !signedOut && goal == null && sync.isLoading;
    final unknown = syncFailed || checking;
    final statusNote = backendUnavailable
        ? 'Máy chủ chưa khả dụng'
        : syncFailed
        ? 'Chưa tải được trạng thái'
        : 'Đang kiểm tra…';
    final (heroKicker, heroTitle, heroSubtitle, heroAction) = goal != null
        ? (
            'Điểm đến của bạn',
            goal.role,
            '${goal.level} · ${goal.technology}',
            'Xem điều kiện đánh giá',
          )
        : syncFailed
        ? (
            'Trạng thái đồng bộ',
            'Chưa kiểm tra được mục tiêu',
            backendUnavailable
                ? 'Máy chủ hiện chưa phản hồi nên ứng dụng chưa kết luận bạn đã có mục tiêu hay chưa.'
                : 'Phiên làm việc cần được xác thực lại để tải mục tiêu đã lưu.',
            'Thử kết nối lại',
          )
        : checking
        ? (
            'Điểm đến của bạn',
            'Đang tải mục tiêu…',
            'Đang đồng bộ mục tiêu nghề nghiệp từ máy chủ.',
            'Đang kiểm tra…',
          )
        : (
            'Điểm đến của bạn',
            'Bạn muốn trở thành ai?',
            'Bắt đầu bằng một mục tiêu nghề nghiệp.',
            'Chọn mục tiêu nghề nghiệp',
          );
    final VoidCallback? heroTap = goal != null
        ? () => context.push('/assessment')
        : syncFailed
        ? () => ref.invalidate(goalRefreshProvider)
        : checking
        ? null
        : () => context.push('/onboarding');
    return AppPage(
      title: 'Hiểu mình hơn.\nTiến xa hơn.',
      eyebrow: 'Mỗi ngày, một bước tiến',
      subtitle: 'Chuẩn bị cho hành trình nghề nghiệp IT của bạn.',
      children: [
        if (sync.hasError) ...[
          if (backendUnavailable) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: StatusBadge(
                failure?.statusCode == 503
                    ? 'Máy chủ tạm ngưng (503)'
                    : 'Máy chủ chưa khả dụng',
                tone: StatusTone.warning,
              ),
            ),
            const SizedBox(height: 10),
            Notice(
              failure?.statusCode == 503
                  ? 'Dịch vụ máy chủ tạm thời chưa khả dụng (503). Chưa thể kiểm tra mục tiêu và tiến độ thực tế của bạn.'
                  : (failure?.message ??
                        'Chưa kết nối được máy chủ. Vui lòng thử lại.'),
              tone: NoticeTone.warning,
            ),
          ] else
            Notice(failure?.message ?? 'Chưa tải được mục tiêu đã lưu.'),
          const SizedBox(height: 12),
          ActionButton(
            'Tải lại mục tiêu',
            secondary: true,
            onPressed: () => ref.invalidate(goalRefreshProvider),
          ),
          const SizedBox(height: 16),
        ],
        Container(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          decoration: BoxDecoration(
            color: AppColors.resolve(context, AppColors.brandNavySurface),
            borderRadius: BorderRadius.circular(AppRadius.hero),
            border: Border.all(
              color: AppColors.resolve(context, AppColors.brandNavyBorder),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Kicker(heroKicker, color: const Color(0xFFEBB694)),
              const SizedBox(height: 18),
              Text(heroTitle, style: heading(26, color: AppColors.brandCream)),
              const SizedBox(height: 10),
              Text(
                heroSubtitle,
                style: const TextStyle(
                  fontFamily: AppTypography.family,
                  color: AppColors.onBrandNavyMuted,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 24),
              CupertinoButton(
                color: AppColors.brandCream,
                disabledColor: AppColors.onBrandNavyMuted,
                borderRadius: BorderRadius.circular(AppRadius.control),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                onPressed: heroTap,
                child: Text(
                  heroAction,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppTypography.family,
                    color: Color(0xFF182338),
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
            Expanded(
              child: _Metric(
                label: 'Hồ sơ năng lực',
                value: '—',
                note: unknown ? statusNote : 'Chưa có đánh giá',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Metric(
                label: 'Tiến độ ôn tập',
                value: '—',
                note: unknown ? statusNote : 'Chưa có dữ liệu',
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
          subtitle: goal != null
              ? '${goal.role} · ${goal.level}'
              : backendUnavailable
              ? 'Chưa kiểm tra được từ máy chủ'
              : 'Vị trí, cấp độ và công nghệ',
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
        Text(label, style: AppTypography.caption(context)),
        const SizedBox(height: 12),
        Text(value, style: heading(30, context: context)),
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
