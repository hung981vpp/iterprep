import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../auth/auth.dart';
import '../profile_providers.dart';
import 'appearance_controller.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _confirmingSignOut = false;

  Future<void> _signOut() async {
    if (_confirmingSignOut || ref.read(authActionProvider).busy) return;
    final accountId = ref.read(authSessionProvider).asData?.value.account?.id;
    if (accountId == null) return;
    setState(() => _confirmingSignOut = true);
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('Đăng xuất?'),
        content: const Text('Bạn có muốn đăng xuất khỏi IterPrep?'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Hủy'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true ||
        ref.read(authSessionProvider).asData?.value.account?.id != accountId) {
      setState(() => _confirmingSignOut = false);
      return;
    }
    final success = await ref.read(authActionProvider.notifier).signOut();
    if (!mounted) return;
    setState(() => _confirmingSignOut = false);
    if (success) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(authSessionProvider).asData?.value.account;
    final profile = ref.watch(accountProfileProvider).asData?.value;
    final action = ref.watch(authActionProvider);
    final dark = ref.watch(brightnessProvider) == Brightness.dark;
    final name = profile?.displayName ?? account?.label ?? 'Chào bạn';
    final email = profile?.email ?? account?.email;
    void openPersonal(String route) =>
        context.push(account == null ? '/login' : route);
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
          const _GroupLabel('Học tập'),
          _SettingsGroup(
            children: [
              _SettingsRow(
                icon: CupertinoIcons.chart_bar_alt_fill,
                title: 'Hồ sơ năng lực',
                subtitle: 'Xem kết quả và kỹ năng cần củng cố',
                onPressed: () => openPersonal('/competency'),
              ),
              const _GroupDivider(),
              _SettingsRow(
                icon: CupertinoIcons.clock,
                title: 'Lịch sử đánh giá',
                subtitle: 'Xem lại các phiên đánh giá đã lưu',
                onPressed: () => openPersonal('/history'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.section),
          const _GroupLabel('Tài khoản & giao diện'),
          _SettingsGroup(
            children: [
              _SettingsRow(
                icon: CupertinoIcons.person_crop_circle,
                title: 'Thông tin cá nhân',
                subtitle: 'Xem tài khoản và cập nhật tên hiển thị',
                onPressed: () => openPersonal('/profile/account'),
              ),
              const _GroupDivider(),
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
          const SizedBox(height: AppSpacing.section),
          const _GroupLabel('Hỗ trợ'),
          _SettingsGroup(
            children: [
              _SettingsRow(
                icon: CupertinoIcons.question_circle,
                title: 'Trung tâm trợ giúp',
                subtitle: 'Tìm hướng dẫn và câu hỏi thường gặp',
                onPressed: () => context.push('/profile/help'),
              ),
              const _GroupDivider(),
              _SettingsRow(
                icon: CupertinoIcons.info_circle,
                title: 'Về IterPrep',
                subtitle: 'Tìm hiểu về ứng dụng',
                onPressed: () => showMessage(
                  context,
                  'IterPrep',
                  'Ứng dụng hỗ trợ chuẩn bị phỏng vấn IT qua đánh giá, '
                      'hồ sơ năng lực và học tập theo mục tiêu.\n\n'
                      'Phiên bản ${const String.fromEnvironment('FLUTTER_BUILD_NAME', defaultValue: '0.1.0')}',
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
                  onPressed: action.busy || _confirmingSignOut
                      ? null
                      : _signOut,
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

class _GroupDivider extends StatelessWidget {
  const _GroupDivider();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 64),
    child: Container(
      height: .5,
      color: AppColors.resolve(context, AppColors.line),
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
