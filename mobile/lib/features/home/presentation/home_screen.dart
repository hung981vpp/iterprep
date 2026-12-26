import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../../learning/presentation/learning_controller.dart';
import '../../../core/network/api_client.dart';
import 'widgets/home_header.dart';
import 'home_dashboard_providers.dart';
import 'widgets/home_dashboard.dart';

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
            'Bước tiếp theo',
            'Khám phá bài đánh giá',
            'Xem bài đánh giá dành cho mục tiêu của bạn.',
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
    final canReadDashboard =
        !signedOut && goal?.id != null && !syncFailed && !sync.isLoading;
    final learning = canReadDashboard
        ? ref.watch(learningControllerProvider)
        : null;
    final currentAssessment = canReadDashboard
        ? ref.watch(homeCurrentAssessmentProvider)
        : null;
    final recentAssessments = canReadDashboard
        ? ref.watch(homeRecentAssessmentsProvider)
        : null;
    final bundle = learning?.bundle;
    final active = bundle?.active;
    final openSession = currentAssessment?.asData?.value;
    if (currentAssessment?.isLoading == false &&
        currentAssessment?.hasError == false &&
        openSession != null &&
        openSession.goalId == goal?.id &&
        !openSession.terminal) {
      heroKicker = 'Phiên đánh giá của bạn';
      heroTitle = openSession.measurementMode == 'EXPLORATORY'
          ? 'Tiếp tục bài thăm dò'
          : 'Tiếp tục bài đánh giá';
      heroSubtitle = openSession.status == 'PAUSED'
          ? 'Bạn có một phiên đang tạm dừng.'
          : 'Phiên của bạn vẫn đang mở.';
      heroAction = 'Tiếp tục đánh giá';
      heroTap = () => context.go('/assessment');
    }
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
    return _HomePage(
      onRefresh: signedOut
          ? null
          : () async {
              final minimumDisplay = Future<void>.delayed(
                const Duration(milliseconds: 1500),
              );
              final refreshingUser = userId;
              try {
                ref.invalidate(goalRefreshProvider);
                await ref.read(goalRefreshProvider.future);
                if (!context.mounted ||
                    ref.read(apiUserIdProvider) != refreshingUser ||
                    ref.read(goalProvider)?.id == null) {
                  return;
                }
                ref.invalidate(homeCurrentAssessmentProvider);
                ref.invalidate(homeRecentAssessmentsProvider);
                await Future.wait<Object?>([
                  ref.read(homeCurrentAssessmentProvider.future),
                  ref.read(homeRecentAssessmentsProvider.future),
                ]);
              } catch (_) {
                // The watched provider renders load failures in Home. Complete the
                // refresh control as well so its indicator never remains stuck.
              } finally {
                await minimumDisplay;
              }
            },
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
        if (goal != null && !signedOut) ...[
          HomeGoalSummary(goal: goal),
          const SizedBox(height: AppSpacing.xl),
        ],
        if (goal?.id != null && !signedOut && !syncFailed) ...[
          Text('Tổng quan học tập', style: AppTypography.section(context)),
          const SizedBox(height: AppSpacing.md),
          HomeOverviewCards(
            goalId: goal!.id!,
            assessment: currentAssessment ?? const AsyncLoading(),
            learning: learning ?? const LearningView(loading: true),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
        _NextStepCard(
          kicker: heroKicker,
          title: heroTitle,
          subtitle: heroSubtitle,
          action: heroAction,
          onPressed: heroTap,
          loading: checking,
        ),
        const SizedBox(height: AppSpacing.section),
        const HomeQuickActions(),
        const SizedBox(height: AppSpacing.section),
        HomeRecentActivity(
          history: goal?.id != null && !signedOut && sync.isLoading
              ? const AsyncLoading()
              : recentAssessments,
          onRetry: canReadDashboard
              ? () => ref.invalidate(homeRecentAssessmentsProvider)
              : null,
        ),
      ],
    );
  }
}

class _HomePage extends StatefulWidget {
  const _HomePage({required this.children, this.onRefresh});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  State<_HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<_HomePage> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Trang chủ',
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        key: const ValueKey('home-page-system-bars'),
        value: appSystemOverlayStyle(CupertinoTheme.brightnessOf(context))
            .copyWith(
              statusBarIconBrightness: Brightness.light,
              statusBarBrightness: Brightness.dark,
            ),
        child: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedBuilder(
                animation: _scroll,
                builder: (context, child) {
                  final pull = _scroll.hasClients && _scroll.offset < 0
                      ? -_scroll.offset
                      : 0.0;
                  return SizedBox(
                    height: MediaQuery.paddingOf(context).top + pull,
                    child: child,
                  );
                },
                child: ColoredBox(
                  key: const ValueKey('home-status-bar-backing'),
                  color: AppColors.resolve(
                    context,
                    AppColors.homeHeaderSurface,
                  ),
                ),
              ),
            ),
            SafeArea(
              child: CustomScrollView(
                controller: _scroll,
                slivers: [
                  if (widget.onRefresh != null)
                    CupertinoSliverRefreshControl(
                      onRefresh: widget.onRefresh,
                      builder: (context, mode, pulled, trigger, extent) {
                        final progress = (pulled / trigger).clamp(0.0, 1.0);
                        return ColoredBox(
                          key: const ValueKey('home-pull-refresh'),
                          color: AppColors.resolve(
                            context,
                            AppColors.homeHeaderSurface,
                          ),
                          child: Center(
                            child: mode == RefreshIndicatorMode.inactive
                                ? const SizedBox.shrink()
                                : mode == RefreshIndicatorMode.drag
                                ? CupertinoActivityIndicator.partiallyRevealed(
                                    color: AppColors.brandCream,
                                    radius: 11,
                                    progress: progress,
                                  )
                                : CupertinoActivityIndicator(
                                    color: AppColors.brandCream,
                                    radius: 11,
                                    animating: !MediaQuery.disableAnimationsOf(
                                      context,
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
                  const SliverToBoxAdapter(child: HomeHeader()),
                  SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: widget.children,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _NextStepCard extends StatelessWidget {
  const _NextStepCard({
    required this.kicker,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onPressed,
    required this.loading,
  });
  final String kicker, title, subtitle, action;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppRadius.hero),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.resolve(context, AppColors.brandNavySurface),
        border: Border.all(
          color: AppColors.resolve(context, AppColors.brandNavyBorder),
        ),
        borderRadius: BorderRadius.circular(AppRadius.hero),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -30,
            right: -34,
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: CustomPaint(
                  size: const Size(190, 190),
                  painter: _JourneyLines(),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      CupertinoIcons.flag,
                      color: AppColors.onBrandNavyMuted,
                      size: 16,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        kicker,
                        style: AppTypography.caption(context)
                            .copyWith(color: AppColors.onBrandNavyMuted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
                Text(
                  title,
                  style: AppTypography.display(context)
                      .copyWith(fontSize: 21, color: AppColors.brandCream),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  subtitle,
                  style: AppTypography.body(
                    context,
                  ).copyWith(fontSize: 14, color: AppColors.onBrandNavyMuted),
                ),
                const SizedBox(height: AppSpacing.xxl),
                CupertinoButton(
                  color: AppColors.brandCream,
                  disabledColor: AppColors.onBrandNavyMuted,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  onPressed: onPressed,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          action,
                          style: AppTypography.bodyStrong(context).copyWith(
                            fontSize: 14,
                            color: AppColors.brandNavy.color,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      if (loading)
                        CupertinoActivityIndicator(
                          radius: 8,
                          color: AppColors.brandNavy.color,
                          animating: !MediaQuery.disableAnimationsOf(context),
                        )
                      else
                        Icon(
                          CupertinoIcons.arrow_right,
                          color: AppColors.brandNavy.color,
                          size: 19,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Decorative path only; it does not represent measured progress.
class _JourneyLines extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * .82, size.height * .28);
    final line = Paint()
      ..color = AppColors.brandCream.withValues(alpha: .055)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final radius in [48.0, 76.0, 104.0, 132.0]) {
      canvas.drawCircle(center, radius, line);
    }
    canvas.drawCircle(
      Offset(center.dx - 72, center.dy + 24),
      5,
      Paint()..color = AppColors.brandCream.withValues(alpha: .12),
    );
  }

  @override
  bool shouldRepaint(_JourneyLines oldDelegate) => false;
}
