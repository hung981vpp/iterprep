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
  });
  final String title;
  final String? eyebrow, subtitle;
  final List<Widget> children;
  final bool back;
  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    child: SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (back)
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
                                        style: AppTypography.bodyStrong(context)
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
                      const PreviewLabel(),
                      const SizedBox(height: 22),
                      if (eyebrow != null) ...[
                        Kicker(eyebrow!),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: heading(30, context: context),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        MutedText(subtitle!),
                      ],
                      const SizedBox(height: AppSpacing.xxl),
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
  );
}
