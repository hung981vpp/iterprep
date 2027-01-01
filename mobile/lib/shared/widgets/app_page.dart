import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import 'kicker.dart';
import 'muted_text.dart';
import 'preview_label.dart';
import 'app_navigation_bar.dart';

class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.children,
    this.eyebrow,
    this.subtitle,
    this.back = false,
    this.compact = false,
    this.loading = false,
    this.onRefresh,
    this.navigationBar,
  });
  final String title;
  final String? eyebrow, subtitle;
  final List<Widget> children;
  final bool back;
  final bool compact, loading;
  final Future<void> Function()? onRefresh;
  final ObstructingPreferredSizeWidget? navigationBar;
  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    navigationBar:
        navigationBar ??
        AppNavigationBar(
          title: title,
          textScaler: MediaQuery.textScalerOf(context),
          onBack: back
              ? () => context.canPop() ? context.pop() : context.go('/home')
              : null,
        ),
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
            if (loading)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Semantics(
                    label: 'Đang tải',
                    child: const CupertinoActivityIndicator(
                      key: ValueKey('page-loading-indicator'),
                    ),
                  ),
                ),
              )
            else
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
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
