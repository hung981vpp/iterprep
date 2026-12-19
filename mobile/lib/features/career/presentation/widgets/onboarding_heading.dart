import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../../core/theme/app_theme.dart';

/// A quiet interview vignette behind the right side of the heading.
class OnboardingHeading extends StatelessWidget {
  const OnboardingHeading({
    super.key,
    required this.title,
    required this.subtitle,
    this.step = 0,
    this.compact = false,
  });

  final String title, subtitle;
  final int step;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          label: compact ? '$title $subtitle' : null,
          child: Text(
            compact ? title.replaceAll('\n', ' ') : title,
            key: const ValueKey('onboarding-heading'),
            style: heading(
              compact ? 16 : 26,
            ).copyWith(color: AppColors.resolve(context, AppColors.headingInk)),
          ),
        ),
        if (!compact) ...[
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
      ],
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (!compact)
          Positioned(
            top: -12,
            right: 0,
            width: 160,
            height: 160,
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
                        key: const ValueKey(
                          'onboarding-interview-illustration',
                        ),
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
          padding: EdgeInsets.only(bottom: compact ? 12 : 28),
          child: _HeadingTextTransition(step: step, child: text),
        ),
      ],
    );
  }
}

/// Text fades down when leaving; incoming text fades up. Artwork stays outside.
class _HeadingTextTransition extends StatelessWidget {
  const _HeadingTextTransition({required this.step, required this.child});

  final int step;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topLeft,
        children: [
          for (final outgoing in previous)
            IgnorePointer(child: ExcludeSemantics(child: outgoing)),
          ?current,
        ],
      ),
      transitionBuilder: (text, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, .12),
            end: Offset.zero,
          ).animate(animation),
          child: text,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(step), child: child),
    );
  }
}
