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
    // The only data Home reads is the saved goal. Assessment results and
    // learning progress are loaded by their own screens, so Home never claims
    // they are empty. It only tells "answered" apart from "could not ask".
    final failure = sync.error is ApiFailure ? sync.error as ApiFailure : null;
    final signedOut = userId == null || failure?.code == 'session_changed';
    final syncFailed = !signedOut && sync.hasError;
    final is503 = syncFailed && failure?.statusCode == 503;
    final backendUnavailable =
        syncFailed && (failure == null || !failure.isDefinitiveRejection);
    final checking = !signedOut && goal == null && sync.isLoading;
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
        if (checking) ...[
          const Align(
            alignment: Alignment.centerLeft,
            child: StatusBadge('Đang đồng bộ mục tiêu', tone: StatusTone.info),
          ),
          const SizedBox(height: 12),
        ],
        if (sync.hasError) ...[
          if (backendUnavailable) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: StatusBadge(
                is503 ? 'Máy chủ tạm ngưng (503)' : 'Lỗi kết nối máy chủ',
                tone: StatusTone.warning,
              ),
            ),
            const SizedBox(height: 10),
            Notice(
              is503
                  ? 'Dịch vụ máy chủ tạm thời chưa khả dụng (503). Chưa thể đồng bộ mục tiêu nghề nghiệp từ máy chủ.'
                  : (failure?.message ??
                        'Chưa kết nối được máy chủ. Vui lòng kiểm tra mạng và thử lại.'),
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
        LayoutBuilder(
          builder: (context, constraints) {
            final stacked =
                constraints.maxWidth < 340 ||
                MediaQuery.textScalerOf(context).scale(14) > 20;
            final competency = _NavCard(
              key: const ValueKey('home-nav-competency'),
              icon: CupertinoIcons.chart_bar_alt_fill,
              title: 'Hồ sơ năng lực',
              description:
                  'Xem mức độ sẵn sàng và bằng chứng theo từng kỹ năng.',
              onTap: () => context.push('/competency'),
            );
            final learning = _NavCard(
              key: const ValueKey('home-nav-learning'),
              icon: CupertinoIcons.book_fill,
              title: 'Lộ trình học',
              description:
                  'Xem nhiệm vụ ưu tiên và bài luyện tập theo mục tiêu.',
              onTap: () => context.go('/learning'),
            );
            return stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      competency,
                      const SizedBox(height: AppSpacing.md),
                      learning,
                    ],
                  )
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: competency),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: learning),
                      ],
                    ),
                  );
          },
        ),
        const SectionTitle('Một chút luyện tập hôm nay'),
        PaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Kicker('Không gian ôn tập'),
              const SizedBox(height: 12),
              Text(
                'Từ kiến thức\nđến sự tự tin.',
                style: heading(24, context: context),
              ),
              const SizedBox(height: 12),
              const MutedText(
                'Theo dõi nhiệm vụ theo kỹ năng mục tiêu, làm bài luyện tập có phạm vi rõ ràng và xem giải thích sau mỗi câu trả lời.',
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
              : checking
              ? 'Đang đồng bộ từ máy chủ'
              : 'Vị trí, cấp độ và công nghệ',
          onTap: () => context.push('/goal'),
        ),
        const SizedBox(height: 12),
        LinkRow(
          icon: CupertinoIcons.clock,
          title: 'Lịch sử đánh giá và học tập',
          subtitle: 'Xem các phiên đánh giá và hoạt động đã ghi nhận',
          onTap: () => context.push('/history'),
        ),
        const SizedBox(height: 24),
        const MutedText(
          'Mục tiêu nghề nghiệp dựa trên khung năng lực đã được chuyên gia công bố. Hồ sơ năng lực và lộ trình học tải dữ liệu riêng khi bạn mở từng mục.',
        ),
      ],
    );
  }
}

/// Neutral shortcut. It states what the destination does and never a result.
class _NavCard extends StatelessWidget {
  const _NavCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });
  final IconData icon;
  final String title, description;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    alignment: Alignment.topLeft,
    onPressed: onTap,
    child: SizedBox(
      width: double.infinity,
      child: PaperCard(
        padding: AppSpacing.lg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.resolve(context, AppColors.tint),
                    borderRadius: BorderRadius.circular(AppRadius.input),
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: AppColors.resolve(context, AppColors.primary),
                  ),
                ),
                const Spacer(),
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 16,
                  color: AppColors.resolve(context, AppColors.muted),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: AppTypography.bodyStrong(context)),
            const SizedBox(height: 4),
            Text(description, style: AppTypography.caption(context)),
          ],
        ),
      ),
    ),
  );
}
