import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../auth/auth_providers.dart';

String homeSalutation(int hour) => switch (hour) {
  >= 5 && < 11 => 'Chào buổi sáng',
  >= 11 && < 14 => 'Chào buổi trưa',
  >= 14 && < 18 => 'Chào buổi chiều',
  _ => 'Chào buổi tối',
};

// Read device-local time again each minute, including after a background pause.
final homeSalutationProvider = StreamProvider.autoDispose<String>((ref) async* {
  yield homeSalutation(DateTime.now().hour);
  yield* Stream<String>.periodic(
    const Duration(minutes: 1),
    (_) => homeSalutation(DateTime.now().hour),
  ).distinct();
});

/// Pinned brand app bar; the greeting remains in the curved banner below it.
class HomeNavigationBar extends StatelessWidget
    implements ObstructingPreferredSizeWidget {
  const HomeNavigationBar({super.key});

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  bool shouldFullyObstruct(BuildContext context) => true;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: appSystemOverlayStyle(CupertinoTheme.brightnessOf(context)).copyWith(
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
    child: ColoredBox(
      color: AppColors.resolve(context, AppColors.homeHeaderSurface),
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.paddingOf(context).top,
            child: ColoredBox(
              key: const ValueKey('home-status-bar-backing'),
              color: AppColors.resolve(context, AppColors.homeHeaderSurface),
            ),
          ),
          SafeArea(
            bottom: false,
            child: SizedBox(
              height: preferredSize.height,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.asset(
                            'assets/branding/app-logo-v1.png',
                            width: 36,
                            height: 36,
                            excludeFromSemantics: true,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'IterPrep',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.section(context).copyWith(
                              color: AppColors.brandCream,
                              fontSize: 25,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Semantics(
                          label: 'Thông báo',
                          child: CupertinoButton(
                            key: const ValueKey('home-notifications'),
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.all(6),
                            onPressed: () => context.push('/notifications'),
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.brandCream,
                              ),
                              child: Icon(
                                CupertinoIcons.bell,
                                size: 18,
                                color: AppColors.homeHeaderSurface.color,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Full-width decorative greeting banner below the fixed brand app bar.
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
    final salutation =
        ref.watch(homeSalutationProvider).asData?.value ??
        homeSalutation(DateTime.now().hour);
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
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 40),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 632),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        name == null || name.isEmpty
                            ? '$salutation!'
                            : '$salutation, $name!',
                        key: const ValueKey('home-greeting'),
                        style: AppTypography.bodyStrong(
                          context,
                        ).copyWith(color: AppColors.brandCream, fontSize: 18),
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
