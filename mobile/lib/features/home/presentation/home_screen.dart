import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../../learning/presentation/learning_controller.dart';
import '../../../core/network/api_client.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goal = ref.watch(goalProvider);
    final sync = ref.watch(goalRefreshProvider);
    final userId = ref.watch(apiUserIdProvider);
    // Reuse the authenticated learning projection; never infer a missing plan
    // from a failed load or calculate competency from task completion.
    final failure = sync.error is ApiFailure ? sync.error as ApiFailure : null;
    final signedOut = userId == null || failure?.code == 'session_changed';
    final syncFailed = !signedOut && sync.hasError;
    final is503 = syncFailed && failure?.statusCode == 503;
    final backendUnavailable =
        syncFailed && (failure == null || !failure.isDefinitiveRejection);
    final checking = !signedOut && goal == null && sync.isLoading;
    var (heroKicker, heroTitle, heroSubtitle, heroAction) = goal != null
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
    VoidCallback? heroTap = goal != null
        ? () => context.push('/assessment')
        : syncFailed
        ? () => ref.invalidate(goalRefreshProvider)
        : checking
        ? null
        : () => context.push('/onboarding');
    final learning =
        !signedOut && goal?.id != null && !syncFailed && !sync.isLoading
        ? ref.watch(learningControllerProvider)
        : null;
    final bundle = learning?.bundle;
    final active = bundle?.active;
    if (learning?.checkpoint.pending != null) {
      heroKicker = 'Yêu cầu đang chờ xác minh';
      heroTitle = 'Tiếp tục từ đúng bước đang làm';
      heroSubtitle = 'Xem kết quả yêu cầu trước khi thực hiện thao tác khác.';
      heroAction = 'Xem trạng thái học';
      heroTap = () => context.go('/learning');
    } else if (active != null &&
        active.goalId == goal?.id &&
        active.status == 'ACTIVE') {
      final remaining = active.tasks.where(
        (task) =>
            {'PENDING', 'IN_PROGRESS'}.contains(task.status) &&
            {'STUDY', 'PRACTICE', 'REASSESS'}.contains(task.type),
      );
      if (!active.usable) {
        heroKicker = 'Lộ trình cần cập nhật';
        heroTitle = 'Kiểm tra bước học hiện tại';
        heroSubtitle = 'Bằng chứng hoặc nguồn học đã thay đổi. Xem hướng khôi phục trước khi tiếp tục.';
        heroAction = 'Xem lộ trình';
        heroTap = () => context.go('/learning');
      } else if (remaining.isNotEmpty) {
        final task = remaining.first;
        heroKicker = 'Bước học tiếp theo';
        heroTitle = task.title;
        heroSubtitle =
            '${goal!.role} · ${switch (task.type) {
              'STUDY' => 'Đọc & tìm hiểu',
              'PRACTICE' => 'Luyện tập áp dụng',
              'REASSESS' => 'Đánh giá lại',
              _ => 'Nhiệm vụ học',
            }}';
        heroAction = 'Tiếp tục học';
        heroTap = () => context.push(
          Uri(
            path:
                '/${task.type == 'REASSESS' ? 'reassessment' : 'practice'}/${active.id}/${task.id}',
            queryParameters: {
              'goal': active.goalId,
              if (task.type == 'REASSESS') 'baseline': active.assessmentId,
            },
          ).toString(),
        );
      } else {
        final allDone =
            active.tasks.isNotEmpty &&
            active.tasks.every((task) => task.status == 'COMPLETED');
        heroKicker = allDone
            ? 'Các bước học đã hoàn thành'
            : 'Xem lại lộ trình';
        heroTitle = allDone
            ? 'Nhìn lại hành trình của bạn'
            : 'Kiểm tra bước học hiện tại';
        heroSubtitle = 'Xem lộ trình và kết quả đã được xác nhận.';
        heroAction = 'Xem lộ trình';
        heroTap = () => context.go('/learning');
      }
    } else if (bundle?.selected?.status == 'DRAFT' &&
        bundle!.selected!.goalId == goal?.id) {
      heroKicker = 'Lộ trình đang chờ bạn';
      heroTitle = 'Xem bản nháp học tập';
      heroSubtitle = 'Bạn xem và xác nhận trước khi bắt đầu học.';
      heroAction = 'Xem bản nháp';
      heroTap = () => context.go('/learning');
    } else if (bundle?.job?.running == true) {
      heroKicker = 'Trợ lý đang chuẩn bị';
      heroTitle = 'Lộ trình của bạn đang được xử lý';
      heroSubtitle = 'Bạn có thể xem trạng thái yêu cầu, không cần gửi thêm.';
      heroAction = 'Xem yêu cầu';
      heroTap = () => context.go('/ai');
    } else if (bundle?.readiness.ready == true) {
      heroKicker = 'Bước học tiếp theo';
      heroTitle = 'Chuẩn bị lộ trình của bạn';
      heroSubtitle = 'Dùng kết quả đủ điều kiện để đề xuất việc học phù hợp.';
      heroAction = 'Đến trợ lý học tập';
      heroTap = () => context.go('/ai');
    }
    return AppPage(
      title: 'Trang chủ',
      compact: true,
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
        ],
        Container(
          padding: const EdgeInsets.all(AppSpacing.xl),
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
