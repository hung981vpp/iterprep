import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../../../core/theme/app_theme.dart';

class OnboardingChoice extends StatelessWidget {
  const OnboardingChoice({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  final String title, subtitle;
  final IconData icon;
  final bool selected, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.resolve(context, AppColors.navy);
    final line = AppColors.resolve(context, AppColors.line);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final fill = selected
        ? (dark ? const Color(0xFF344336) : const Color(0xFFE8EEDF))
        : AppColors.resolve(context, AppColors.surface);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? AppColors.resolve(context, AppColors.success)
                  : line,
              width: 1.2,
            ),
          ),
          child: GlassButton.custom(
            label: title,
            onTap: onTap,
            enabled: enabled,
            isSelected: selected,
            width: double.infinity,
            quality: GlassQuality.standard,
            shape: const LiquidRoundedSuperellipse(borderRadius: 17),
            settings: const LiquidGlassSettings(
              bodyMode: GlassBodyMode.clear,
              thickness: 6,
              blur: 4,
              lightIntensity: .12,
              fresnelStrength: .2,
              chromaticAberration: 0,
              saturation: 1,
              glowIntensity: 0,
              shadowElevation: 0,
            ),
            tintColor: fill.withValues(alpha: .82),
            stretch: reduced ? 0 : .12,
            interactionScale: reduced ? 1 : 1.015,
            glowOpacity: .06,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.resolve(
                              context,
                              AppColors.success,
                            ).withValues(alpha: .09)
                          : AppColors.resolve(context, AppColors.tint),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, size: 24, color: ink),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: ink,
                            fontSize: 16,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: AppColors.resolve(context, AppColors.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AnimatedSwitcher(
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    child: Icon(
                      selected
                          ? CupertinoIcons.check_mark_circled_solid
                          : CupertinoIcons.circle,
                      key: ValueKey(selected),
                      size: 24,
                      color: selected ? ink : line,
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
