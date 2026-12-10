import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../../core/theme/app_theme.dart';

/// Stays anchored while the completed portion sweeps across the next segment.
class OnboardingProgress extends StatelessWidget {
  const OnboardingProgress({super.key, required this.step})
    : assert(step >= 0 && step < 3);

  final int step;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final target = step + 1.0;
    final track = AppColors.resolve(context, AppColors.line);
    final fill = AppColors.resolve(context, AppColors.success);
    return Semantics(
      key: const ValueKey('onboarding-progress'),
      label: 'Bước ${step + 1} trên 3',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: target, end: target),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 340),
        curve: Curves.easeInOutCubic,
        builder: (context, value, _) => Row(
          children: [
            for (var index = 0; index < 3; index++)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: index == 2 ? 0 : 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      height: 3,
                      child: ColoredBox(
                        color: track,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: (value - index).clamp(0.0, 1.0),
                            heightFactor: 1,
                            child: ColoredBox(
                              key: ValueKey('onboarding-progress-fill-$index'),
                              color: fill,
                            ),
                          ),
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
}
