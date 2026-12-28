import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../auth/auth_providers.dart';

/// Full-width decorative banner. Home owns safe areas and system-bar contrast.
class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref
        .watch(authSessionProvider)
        .asData
        ?.value
        .account
        ?.displayName
        ?.trim();
    return ClipPath(
      clipper: const _BannerCurve(),
      child: ColoredBox(
        color: AppColors.resolve(context, AppColors.homeHeaderSurface),
        child: Stack(
          children: [
            const Positioned.fill(
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: CustomPaint(painter: _BannerStripes()),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                MediaQuery.paddingOf(context).top + 12,
                24,
                40,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 632),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              label: 'IterPrep',
                              child: ExcludeSemantics(
                                child: MediaQuery.withClampedTextScaling(
                                  maxScaleFactor: 1.3,
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.asset(
                                          'assets/branding/app-logo-v1.png',
                                          width: 36,
                                          height: 36,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          'IterPrep',
                                          style: AppTypography.section(context)
                                              .copyWith(
                                                color: AppColors.brandCream,
                                                fontSize: 25,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _HeaderButton(
                            key: const ValueKey('home-header-assistant'),
                            label: 'Mở AI Agent',
                            icon: CupertinoIcons.chat_bubble_2,
                            onPressed: () => context.go('/ai'),
                          ),
                          const SizedBox(width: 8),
                          _HeaderButton(
                            key: const ValueKey('home-profile'),
                            label: 'Mở trang cá nhân',
                            icon: CupertinoIcons.person,
                            onPressed: () => context.go('/profile'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        name == null || name.isEmpty
                            ? 'Chào bạn!'
                            : 'Chào bạn, $name!',
                        key: const ValueKey('home-greeting'),
                        style: AppTypography.bodyStrong(
                          context,
                        ).copyWith(color: AppColors.brandCream, fontSize: 16),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Một bước nhỏ, gần hơn với mục tiêu.',
                        style: AppTypography.caption(context)
                            .copyWith(color: AppColors.brandCream),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      child: Container(
        width: 48,
        height: 48,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.brandCream,
        ),
        child: Icon(icon, size: 22, color: AppColors.homeHeaderSurface.color),
      ),
    ),
  );
}

class _BannerCurve extends CustomClipper<Path> {
  const _BannerCurve();

  @override
  Path getClip(Size size) => Path()
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height - 24)
    ..quadraticBezierTo(size.width / 2, size.height + 16, 0, size.height - 24)
    ..close();

  @override
  bool shouldReclip(_BannerCurve oldClipper) => false;
}

class _BannerStripes extends CustomPainter {
  const _BannerStripes();

  @override
  void paint(Canvas canvas, Size size) {
    final light = Paint()..color = AppColors.brandCream.withValues(alpha: .08);
    final dark = Paint()
      ..color = AppColors.brandNavy.color.withValues(alpha: .14);
    canvas.drawPath(
      Path()
        ..moveTo(size.width * .16, 0)
        ..lineTo(size.width * .38, 0)
        ..lineTo(size.width * .20, size.height)
        ..lineTo(-size.width * .02, size.height)
        ..close(),
      light,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width * .90, 0)
        ..lineTo(size.width * 1.10, 0)
        ..lineTo(size.width * .85, size.height)
        ..lineTo(size.width * .65, size.height)
        ..close(),
      dark,
    );
  }

  @override
  bool shouldRepaint(_BannerStripes oldDelegate) => false;
}
