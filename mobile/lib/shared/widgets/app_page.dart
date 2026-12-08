import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import 'preview_label.dart';
import 'kicker.dart';
import 'muted_text.dart';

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
                          child: CupertinoButton(
                            padding: const EdgeInsets.only(right: 16),
                            onPressed: () => context.canPop()
                                ? context.pop()
                                : context.go('/home'),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.chevron_left, size: 18),
                                SizedBox(width: 4),
                                Text('Quay lại'),
                              ],
                            ),
                          ),
                        ),
                      const PreviewLabel(),
                      const SizedBox(height: 28),
                      if (eyebrow != null) ...[
                        Kicker(eyebrow!),
                        const SizedBox(height: 8),
                      ],
                      Semantics(
                        header: true,
                        child: Text(title, style: heading(32)),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 12),
                        MutedText(subtitle!),
                      ],
                      const SizedBox(height: 28),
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
