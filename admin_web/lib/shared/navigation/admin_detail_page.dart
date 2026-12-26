import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/admin_theme.dart';

/// A route-backed drawer keeps deep links and the parent list's state intact.
Page<void> adminDetailPage(GoRouterState state, Widget child) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      name: state.name,
      opaque: false,
      barrierDismissible: true,
      barrierColor: const Color(0x66000000),
      barrierLabel: 'Đóng chi tiết',
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      transitionsBuilder: (context, animation, secondary, child) {
        if (AdminMotion.resolve(context) == Duration.zero) return child;
        return SlideTransition(
          position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            ),
          ),
          child: child,
        );
      },
      child: AdminDetailDrawer(child: child),
    );

class AdminDetailDrawer extends StatelessWidget {
  const AdminDetailDrawer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void close() => context.pop();
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
      child: Focus(
        autofocus: true,
        child: Align(
          alignment: Alignment.centerRight,
          child: LayoutBuilder(
            builder: (context, box) => SizedBox(
              key: const ValueKey('admin-detail-drawer'),
              width: (MediaQuery.sizeOf(context).width * .5).clamp(
                0,
                box.maxWidth < 1040 ? box.maxWidth : 1040,
              ),
              height: box.maxHeight,
              child: Material(
                color: KiteColors.of(context).background,
                elevation: 0,
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: KiteSpace.xl,
                          vertical: KiteSpace.sm,
                        ),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: KiteColors.of(context).border,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Thông tin chi tiết',
                                style: KiteText.of(context).muted,
                              ),
                            ),
                            Semantics(
                              label: 'Đóng chi tiết',
                              button: true,
                              child: ShadIconButton.ghost(
                                key: const ValueKey('close-detail-drawer'),
                                icon: const Icon(LucideIcons.x, size: 18),
                                onPressed: close,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, content) => MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                              size: Size(content.maxWidth, content.maxHeight),
                            ),
                            child: child,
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
      ),
    );
  }
}
