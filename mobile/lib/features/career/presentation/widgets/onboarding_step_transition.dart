import 'package:cupertino_ui/cupertino_ui.dart';

/// Keeps navigation fixed while moving between the three onboarding steps.
class OnboardingStepTransition extends StatefulWidget {
  const OnboardingStepTransition({
    super.key,
    required this.step,
    required this.child,
  });

  final int step;
  final Widget child;

  @override
  State<OnboardingStepTransition> createState() =>
      _OnboardingStepTransitionState();
}

class _OnboardingStepTransitionState extends State<OnboardingStepTransition> {
  double _direction = 1;

  @override
  void didUpdateWidget(covariant OnboardingStepTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.step != oldWidget.step) {
      _direction = widget.step > oldWidget.step ? 1 : -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;

    final currentKey = ValueKey(widget.step);
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 340),
        switchInCurve: Curves.easeInOutCubic,
        switchOutCurve: Curves.easeInOutCubic,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          fit: StackFit.expand,
          children: [
            for (final previous in previousChildren)
              IgnorePointer(child: ExcludeSemantics(child: previous)),
            ?currentChild,
          ],
        ),
        transitionBuilder: (child, animation) {
          final entering = child.key == currentKey;
          return SlideTransition(
            position: Tween<Offset>(
              begin: Offset(entering ? _direction : -_direction, 0),
              end: Offset.zero,
            ).animate(animation),
            child: FadeTransition(opacity: animation, child: child),
          );
        },
        child: KeyedSubtree(key: currentKey, child: widget.child),
      ),
    );
  }
}
