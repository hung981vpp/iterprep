import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../auth/auth.dart';
import '../../career/career.dart';
import '../profile_providers.dart';
import 'appearance_controller.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(authSessionProvider).asData?.value.account;
    final profile = ref.watch(accountProfileProvider).asData?.value;
    final action = ref.watch(authActionProvider);
    final dark = ref.watch(brightnessProvider) == Brightness.dark;
    final name = profile?.displayName ?? account?.label ?? 'Chào bạn';
    final email = profile?.email ?? account?.email;
    final goalState = account == null ? null : ref.watch(goalRefreshProvider);
    return _ProfileBackground(
      child: AppPage(
        title: 'Cá nhân',
        compact: true,
        children: [
          CupertinoButton(
            key: const ValueKey('profile-account'),
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            onPressed: () =>
                context.push(account == null ? '/login' : '/profile/account'),
            child: Column(
              children: [
                _ProfileAvatar(name: name, imageUrl: account?.avatarUrl),
                const SizedBox(height: AppSpacing.md),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        textAlign: TextAlign.center,
                        style: AppTypography.section(context)
                            .copyWith(fontSize: 24),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    const _Disclosure(),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  account == null
                      ? 'Đăng nhập để lưu hành trình học'
                      : email ?? 'Quản lý tài khoản',
                  textAlign: TextAlign.center,
                  style: AppTypography.caption(context).copyWith(fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.page),
          _ProfileGoal(
            state: goalState,
            onPressed: account == null
                ? () => context.push('/login')
                : goalState!.isLoading
                ? null
                : goalState.hasError
                ? () => ref.invalidate(goalRefreshProvider)
                : goalState.value == null
                ? () => context.push('/onboarding')
                : () => context.push('/goal/history'),
          ),
          const SizedBox(height: AppSpacing.md),
          _SettingsGroup(
            children: [
              _SettingsRow(
                icon: CupertinoIcons.clock,
                title: 'Lịch sử học tập',
                subtitle: 'Xem lại đánh giá và các buổi luyện tập',
                onPressed: () => context.push('/history'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.section),
          const _GroupLabel('Tùy chỉnh'),
          _SettingsGroup(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
                child: Row(
                  children: [
                    const _RowIcon(CupertinoIcons.moon_stars),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chế độ tối',
                            style: AppTypography.body(context),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            dark
                                ? 'Dịu mắt trong không gian tối'
                                : 'Đang dùng giao diện sáng',
                            style: AppTypography.caption(context),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Semantics(
                      label: 'Chế độ tối',
                      child: CupertinoSwitch(
                        value: dark,
                        onChanged: (value) async {
                          try {
                            await ref
                                .read(brightnessProvider.notifier)
                                .setDark(value);
                          } catch (_) {
                            if (context.mounted) {
                              await showMessage(
                                context,
                                'Chưa lưu được',
                                'Vui lòng thử đổi giao diện lại.',
                              );
                            }
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (account != null) ...[
            const SizedBox(height: AppSpacing.lg),
            _SettingsGroup(
              children: [
                _SettingsRow(
                  icon: CupertinoIcons.square_arrow_right,
                  title: 'Đăng xuất',
                  destructive: true,
                  busy: action.busy,
                  onPressed: action.busy
                      ? null
                      : () => ref.read(authActionProvider.notifier).signOut(),
                ),
              ],
            ),
          ],
          if (action.message != null) ...[
            const SizedBox(height: AppSpacing.md),
            Notice(action.message!),
          ],
          const SizedBox(height: AppSpacing.xl),
          Center(
            child: Text(
              'Phiên bản ${const String.fromEnvironment('FLUTTER_BUILD_NAME', defaultValue: '0.1.0')}',
              textAlign: TextAlign.center,
              style: AppTypography.caption(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileGoal extends StatelessWidget {
  const _ProfileGoal({required this.state, required this.onPressed});

  final AsyncValue<CareerGoal?>? state;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final loading = state?.isLoading ?? false;
    final failed = state?.hasError ?? false;
    final goal = loading || failed ? null : state?.value;
    final title = state == null
        ? 'Điểm đến tiếp theo của bạn'
        : loading
        ? 'Đang tải mục tiêu…'
        : failed
        ? 'Chưa tải được mục tiêu'
        : goal?.role ?? 'Bạn muốn trở thành ai?';
    final detail = state == null
        ? 'Đăng nhập để chọn hướng học phù hợp.'
        : loading
        ? 'Đang lấy mục tiêu bạn đã lưu.'
        : failed
        ? 'Thử kết nối lại để xem mục tiêu đã lưu.'
        : goal == null
        ? 'Chọn vị trí và công nghệ bạn muốn chinh phục.'
        : null;
    final action = state == null
        ? 'Đăng nhập để bắt đầu'
        : loading
        ? 'Đang tải'
        : failed
        ? 'Thử lại'
        : goal == null
        ? 'Chọn mục tiêu'
        : 'Xem mục tiêu';
    return CupertinoButton(
      key: const ValueKey('profile-goal'),
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.xl),
        decoration: BoxDecoration(
          color: AppColors.resolve(context, AppColors.brandNavySurface),
          borderRadius: BorderRadius.circular(AppRadius.hero),
          border: Border.all(
            color: AppColors.resolve(context, AppColors.brandNavyBorder),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const ExcludeSemantics(
                  child: Icon(
                    CupertinoIcons.flag,
                    size: 18,
                    color: AppColors.onBrandNavyMuted,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Mục tiêu của tôi',
                    style: AppTypography.caption(context)
                        .copyWith(color: AppColors.onBrandNavyMuted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              title,
              style: AppTypography.section(context)
                  .copyWith(fontSize: 22, color: AppColors.brandCream),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (detail != null)
              Text(
                detail,
                style: AppTypography.caption(context)
                    .copyWith(color: AppColors.onBrandNavyMuted),
              )
            else
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final text in [goal!.level, goal.technology])
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.brandCream.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text(
                        text,
                        style: AppTypography.caption(context)
                            .copyWith(color: AppColors.brandCream),
                      ),
                    ),
                ],
              ),
            const SizedBox(height: AppSpacing.lg),
            Container(
              height: .5,
              color: AppColors.brandCream.withValues(alpha: .2),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    action,
                    style: AppTypography.bodyStrong(context)
                        .copyWith(fontSize: 14, color: AppColors.brandCream),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                if (loading)
                  const CupertinoActivityIndicator(color: AppColors.brandCream)
                else
                  const ExcludeSemantics(
                    child: Icon(
                      CupertinoIcons.arrow_right,
                      size: 18,
                      color: AppColors.brandCream,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileBackground extends StatelessWidget {
  const _ProfileBackground({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final background = AppColors.resolve(context, AppColors.background);
    final accent = AppColors.resolve(context, AppColors.brandTerracotta);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          stops: const [0, .4, 1],
          colors: [
            Color.lerp(background, accent, .12)!,
            background,
            background,
          ],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: 36,
            right: 0,
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: CustomPaint(
                  size: const Size(260, 300),
                  painter: _ProfileLines(accent),
                ),
              ),
            ),
          ),
          CupertinoTheme(
            data: CupertinoTheme.of(context)
                .copyWith(scaffoldBackgroundColor: const Color(0x00000000)),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _ProfileLines extends CustomPainter {
  const _ProfileLines(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width + 20, 10);
    canvas.drawCircle(
      center,
      118,
      Paint()..color = color.withValues(alpha: .035),
    );
    final stroke = Paint()
      ..color = color.withValues(alpha: .085)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8;
    for (final radius in [146.0, 190.0, 234.0]) {
      canvas.drawCircle(center, radius, stroke);
    }
  }

  @override
  bool shouldRepaint(_ProfileLines oldDelegate) => oldDelegate.color != color;
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.name, this.imageUrl});
  final String name;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final initials = words.isEmpty
        ? '?'
        : '${words.first.characters.first}${words.length > 1 ? words.last.characters.first : ''}'
              .toUpperCase();
    final fallback = Center(
      child: Text(
        initials,
        style: AppTypography.section(context)
            .copyWith(color: AppColors.resolve(context, AppColors.primary)),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.resolve(context, AppColors.line)),
        ),
        child: ClipOval(
          child: Container(
            width: 80,
            height: 80,
            color: AppColors.resolve(context, AppColors.tint),
            child: imageUrl == null
                ? fallback
                : Image.network(
                    imageUrl!,
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                    frameBuilder: (_, child, frame, _) =>
                        frame == null ? fallback : child,
                    errorBuilder: (_, _, _) => fallback,
                  ),
          ),
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: AppSpacing.lg, bottom: AppSpacing.sm),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: AppTypography.caption(context)
            .copyWith(fontWeight: FontWeight.w600),
      ),
    ),
  );
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppRadius.card),
    child: ColoredBox(
      color: AppColors.resolve(context, AppColors.surface),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.onPressed,
    this.subtitle,
    this.destructive = false,
    this.busy = false,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onPressed;
  final bool destructive, busy;
  @override
  Widget build(BuildContext context) {
    final color = AppColors.resolve(
      context,
      destructive ? AppColors.error : AppColors.ink,
    );
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: 18,
      ),
      onPressed: onPressed,
      child: Row(
        children: [
          _RowIcon(icon, color: color),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.body(context).copyWith(color: color),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(subtitle!, style: AppTypography.caption(context)),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (busy)
            const CupertinoActivityIndicator()
          else if (!destructive)
            const _Disclosure(),
        ],
      ),
    );
  }
}

class _RowIcon extends StatelessWidget {
  const _RowIcon(this.icon, {this.color});
  final IconData icon;
  final Color? color;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: AppColors.resolve(context, AppColors.paper),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Icon(
        icon,
        size: 21,
        color: color ?? AppColors.resolve(context, AppColors.ink),
      ),
    ),
  );
}

class _Disclosure extends StatelessWidget {
  const _Disclosure();
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Icon(
      CupertinoIcons.chevron_right,
      size: 14,
      color: AppColors.resolve(context, AppColors.muted),
    ),
  );
}
