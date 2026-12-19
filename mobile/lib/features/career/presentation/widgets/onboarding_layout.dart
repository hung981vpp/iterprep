import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../../../core/theme/app_theme.dart';
import 'onboarding_heading.dart';
import 'onboarding_progress.dart';
import 'onboarding_step_transition.dart';

class OnboardingLayout extends StatelessWidget {
  const OnboardingLayout({
    super.key,
    required this.step,
    required this.title,
    required this.subtitle,
    required this.children,
    required this.onPrevious,
    required this.onContinue,
    required this.canContinue,
    this.saving = false,
  });

  final int step;
  final String title, subtitle;
  final List<Widget> children;
  final VoidCallback onPrevious, onContinue;
  final bool canContinue, saving;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.resolve(context, AppColors.headingInk);
    final paper = AppColors.resolve(context, AppColors.paper);
    final compact =
        MediaQuery.sizeOf(context).height < 500 ||
        MediaQuery.textScalerOf(context).scale(14) > 23;
    final nextLabel = step == 2 ? 'Hoàn tất' : 'Tiếp tục';
    final showArrows = MediaQuery.textScalerOf(context).scale(14) <= 21;
    final nextFlex = showArrows ? 2 : 1;
    final availableWidth =
        math.min(MediaQuery.sizeOf(context).width, 460.0) - 60;
    double labelHeight(String text, int flex) {
      final painter =
          TextPainter(
            text: TextSpan(text: text, style: _StepButton.textStyle),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(
            maxWidth: math.max(
              1,
              availableWidth * flex / (1 + nextFlex) -
                  28 -
                  (showArrows ? 28 : 0),
            ),
          );
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final buttonHeight = math.max(
      56.0,
      math.max(labelHeight('Trước', 1), labelHeight(nextLabel, nextFlex)) + 28,
    );
    final progress = OnboardingProgress(step: step);

    return GlassScaffold(
      key: const ValueKey('career-onboarding'),
      backgroundColor: paper,
      edgeFade: false,
      extendBody: false,
      bottomBarHeight: buttonHeight + 24,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!compact) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Mục tiêu học tập',
                                style: AppTypography.bodyStrong(context),
                              ),
                            ),
                            Text(
                              '${step + 1}/3',
                              style: AppTypography.caption(context),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (compact) ...[
                        Semantics(
                          header: true,
                          label: '$title $subtitle',
                          child: Text(
                            title.replaceAll('\n', ' '),
                            key: const ValueKey('onboarding-heading'),
                            style: heading(16).copyWith(color: ink),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ] else
                        const SizedBox(height: 14),
                      progress,
                      SizedBox(height: compact ? 12 : 24),
                    ],
                  ),
                ),
                Expanded(
                  child: OnboardingStepTransition(
                    step: step,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!compact)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: OnboardingHeading(
                              title: title,
                              subtitle: subtitle,
                            ),
                          ),
                        Expanded(
                          child: ListView(
                            key: ValueKey('onboarding-options-$step'),
                            padding: const EdgeInsets.fromLTRB(24, 2, 24, 16),
                            children: children,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomBar: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
              child: Row(
                children: [
                  Expanded(
                    child: _StepButton(
                      buttonKey: const ValueKey('onboarding-previous'),
                      label: 'Trước',
                      height: buttonHeight,
                      primary: false,
                      enabled: step > 0 && !saving,
                      showArrow: showArrows,
                      onTap: onPrevious,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: nextFlex,
                    child: _StepButton(
                      buttonKey: const ValueKey('onboarding-continue'),
                      label: nextLabel,
                      height: buttonHeight,
                      primary: true,
                      enabled: canContinue && !saving,
                      showArrow: showArrows,
                      onTap: onContinue,
                      saving: saving,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.buttonKey,
    required this.label,
    required this.height,
    required this.primary,
    required this.enabled,
    required this.showArrow,
    required this.onTap,
    this.saving = false,
  });

  static const textStyle = TextStyle(
    fontFamily: 'BeVietnamPro',
    fontSize: 14,
    height: 1.35,
    fontWeight: FontWeight.w600,
  );

  final Key buttonKey;
  final String label;
  final double height;
  final bool primary, enabled, showArrow, saving;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final foreground = AppColors.resolve(
      context,
      !enabled
          ? AppColors.disabledInk
          : primary
          ? AppColors.onInteractivePrimary
          : AppColors.onInteractiveSecondary,
    );

    return GlassButton.custom(
      key: buttonKey,
      label: label,
      enabled: enabled,
      onTap: onTap,
      width: double.infinity,
      height: height,
      quality: GlassQuality.standard,
      shape: const LiquidRoundedSuperellipse(borderRadius: 28),
      tintColor: AppColors.resolve(
        context,
        !enabled
            ? AppColors.disabledFill
            : primary
            ? AppColors.interactivePrimary
            : AppColors.interactiveSecondary,
      ),
      style: primary ? GlassButtonStyle.prominent : GlassButtonStyle.filled,
      settings: const LiquidGlassSettings(
        bodyMode: GlassBodyMode.clear,
        thickness: 10,
        blur: 4,
        lightIntensity: .18,
        fresnelStrength: .3,
        chromaticAberration: 0,
        saturation: 1,
        glowIntensity: 0,
        shadowElevation: .5,
      ),
      stretch: reduced ? 0 : .15,
      interactionScale: reduced ? 1 : 1.02,
      glowOpacity: .08,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: saving
            ? CupertinoActivityIndicator(color: foreground)
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (showArrow && !primary) ...[
                    Icon(
                      CupertinoIcons.arrow_left,
                      color: foreground,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: textStyle.copyWith(color: foreground),
                    ),
                  ),
                  if (showArrow && primary) ...[
                    const SizedBox(width: 10),
                    Icon(
                      CupertinoIcons.arrow_right,
                      color: foreground,
                      size: 18,
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
