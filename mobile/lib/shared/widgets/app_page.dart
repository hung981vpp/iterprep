import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import 'kicker.dart';
import 'muted_text.dart';
import 'preview_label.dart';

class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.children,
    this.eyebrow,
    this.subtitle,
    this.back = false,
    this.compact = false,
    this.onRefresh,
    this.navigationBar,
  });
  final String title;
  final String? eyebrow, subtitle;
  final List<Widget> children;
  final bool back;
  final bool compact;
  final Future<void> Function()? onRefresh;
  final ObstructingPreferredSizeWidget? navigationBar;
  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    navigationBar:
        navigationBar ??
        (compact && back
            ? CupertinoNavigationBar(
                backgroundColor: AppColors.resolve(
                  context,
                  AppColors.background,
                ),
                border: null,
                automaticallyImplyLeading: false,
                middle: const SizedBox.shrink(),
                leading: back
                    ? CupertinoNavigationBarBackButton(
                        previousPageTitle: 'Quay lại',
                        color: AppColors.resolve(context, AppColors.ink),
                        onPressed: () => context.canPop()
                            ? context.pop()
                            : context.go('/home'),
                      )
                    : null,
              )
            : null),
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      label: title,
      child: SafeArea(
        child: CustomScrollView(
          physics: onRefresh == null
              ? null
              : const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
          slivers: [
            if (onRefresh != null)
              CupertinoSliverRefreshControl(onRefresh: onRefresh),
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (back && !compact)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.md,
                              ),
                              child: CupertinoButton(
                                padding: EdgeInsets.zero,
                                onPressed: () => context.canPop()
                                    ? context.pop()
                                    : context.go('/home'),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: AppColors.resolve(
                                      context,
                                      AppColors.tint,
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.pill,
                                    ),
                                    border: Border.all(
                                      color: AppColors.resolve(
                                        context,
                                        AppColors.line,
                                      ),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.lg,
                                      vertical: 11,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          CupertinoIcons.chevron_left,
                                          size: 16,
                                          color: AppColors.resolve(
                                            context,
                                            AppColors.headingInk,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Quay lại',
                                          style:
                                              AppTypography.bodyStrong(context)
                                                  .copyWith(
                                                    fontSize: 14,
                                                    color: AppColors.resolve(
                                                      context,
                                                      AppColors.headingInk,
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
                        if (!compact) ...[
                          const PreviewLabel(),
                          const SizedBox(height: 22),
                          if (eyebrow != null) ...[
                            Kicker(eyebrow!),
                            const SizedBox(height: AppSpacing.sm),
                          ],
                        ],
                        if (subtitle != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          MutedText(subtitle!),
                        ],
                        SizedBox(
                          height: compact ? AppSpacing.lg : AppSpacing.xxl,
                        ),
                        ...children,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
