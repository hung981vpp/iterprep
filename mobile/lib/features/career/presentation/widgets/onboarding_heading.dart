import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../../core/theme/app_theme.dart';

/// A quiet interview vignette behind the right side of the heading.
class OnboardingHeading extends StatelessWidget {
  const OnboardingHeading({
    super.key,
    required this.title,
    required this.subtitle,
  });

  final String title, subtitle;

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    return Stack(
      children: [
        Positioned(
          top: -12,
          right: 0,
          width: 160,
          bottom: 0,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Opacity(
                opacity: dark ? .28 : .18,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
                    stops: [0, .40],
                  ).createShader(bounds),
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFFFFFFFF),
                        Color(0xFFFFFFFF),
                        Color(0x00FFFFFF),
                      ],
                      stops: [0, .55, 1],
                    ).createShader(bounds),
                    child: Image.asset(
                      'assets/auth/interview-pair-v1.png',
                      key: const ValueKey('onboarding-interview-illustration'),
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      cacheWidth: 480,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  key: const ValueKey('onboarding-heading'),
                  style: heading(26).copyWith(
                    color: AppColors.resolve(context, AppColors.headingInk),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                subtitle,
                style: TextStyle(
                  color: AppColors.resolve(context, AppColors.muted),
                  fontSize: 13,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
