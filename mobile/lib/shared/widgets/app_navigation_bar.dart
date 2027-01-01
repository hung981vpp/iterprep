import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';

/// Opaque, pinned Cupertino page chrome with room for 48px action targets.
class AppNavigationBar extends StatelessWidget
    implements ObstructingPreferredSizeWidget {
  const AppNavigationBar({
    super.key,
    required this.title,
    this.trailing,
    this.onBack,
    this.textScaler = TextScaler.noScaling,
  });

  final String title;
  final Widget? trailing;
  final VoidCallback? onBack;
  final TextScaler textScaler;

  @override
  Size get preferredSize =>
      Size.fromHeight(math.max(56, textScaler.scale(18) * 1.3 + 16));

  @override
  bool shouldFullyObstruct(BuildContext context) => true;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle(
      statusBarIconBrightness:
          CupertinoTheme.brightnessOf(context) == Brightness.dark
          ? Brightness.light
          : Brightness.dark,
      statusBarBrightness: CupertinoTheme.brightnessOf(context),
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.resolve(context, AppColors.background),
        border: Border(
          bottom: BorderSide(
            color: AppColors.resolve(context, AppColors.line),
            width: 0.5,
          ),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: preferredSize.height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Row(
              children: [
                if (onBack != null) ...[
                  Semantics(
                    label: 'Quay lại',
                    button: true,
                    onTap: onBack,
                    child: ExcludeSemantics(
                      child: SizedBox(
                        width: 56,
                        height: 48,
                        child: CupertinoNavigationBarBackButton(
                          previousPageTitle: '',
                          color: AppColors.resolve(
                            context,
                            AppColors.headingInk,
                          ),
                          onPressed: onBack,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      textScaler: textScaler,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong(context).copyWith(
                        fontSize: 18,
                        height: 1.3,
                        color: AppColors.resolve(context, AppColors.headingInk),
                      ),
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: AppSpacing.md),
                  trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
