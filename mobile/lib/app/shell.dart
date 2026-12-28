import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/app_theme.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;
  static const _labels = [
    'Trang chủ',
    'Đánh giá',
    'Ôn tập',
    'AI Agent',
    'Cá nhân',
  ];
  static const _icons = [
    CupertinoIcons.house,
    CupertinoIcons.doc_checkmark,
    CupertinoIcons.book,
    CupertinoIcons.sparkles,
    CupertinoIcons.person,
  ];
  static const _activeIcons = [
    CupertinoIcons.house_fill,
    CupertinoIcons.doc_checkmark_fill,
    CupertinoIcons.book_fill,
    CupertinoIcons.sparkles,
    CupertinoIcons.person_fill,
  ];

  void _select(int index) =>
      shell.goBranch(index, initialLocation: index == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final assistant = shell.currentIndex == 3;
    final hideTabs = assistant && media.viewInsets.bottom > 0;
    return CupertinoPageScaffold(
      backgroundColor: AppColors.resolve(context, AppColors.background),
      // The assistant page owns its keyboard inset; subtract it only once.
      resizeToAvoidBottomInset: !assistant,
      child: Column(
        children: [
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              // The navigation row already owns the bottom system safe area.
              removeBottom: true,
              child: shell,
            ),
          ),
          if (hideTabs)
            SizedBox(
              // Keep the transcript steady while the IME replaces the tab row.
              height: math.max(
                0,
                _tabBarHeight(context) +
                    media.viewPadding.bottom -
                    media.viewInsets.bottom,
              ),
            ),
          if (!hideTabs) _bottomNavigation(context),
        ],
      ),
    );
  }

  Widget _bottomNavigation(BuildContext context) {
    final selectedColor = AppColors.resolve(context, AppColors.primary);
    final inactiveColor = AppColors.resolve(context, AppColors.tabUnselected);
    return Container(
      key: const ValueKey('main-flat-tabs'),
      decoration: BoxDecoration(
        color: AppColors.resolve(context, AppColors.background),
        border: Border(
          top: BorderSide(
            width: 0.5,
            color: AppColors.resolve(context, AppColors.line),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: _tabBarHeight(context),
          child: Row(
            children: [
              for (var index = 0; index < _labels.length; index++)
                Expanded(
                  child: Semantics(
                    key: ValueKey('main-tab-$index'),
                    label: _labels[index],
                    selected: index == shell.currentIndex,
                    button: true,
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(48, 48),
                      onPressed: () => _select(index),
                      child: ExcludeSemantics(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              index == shell.currentIndex
                                  ? _activeIcons[index]
                                  : _icons[index],
                              size: 24,
                              color: index == shell.currentIndex
                                  ? selectedColor
                                  : inactiveColor,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _labels[index],
                              textAlign: TextAlign.center,
                              style: AppTypography.tabLabel(
                                index == shell.currentIndex
                                    ? selectedColor
                                    : inactiveColor,
                                selected: index == shell.currentIndex,
                              ),
                            ),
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

  // Keep full-size labels when accessibility text wraps onto multiple lines.
  double _tabBarHeight(BuildContext context) {
    final mediaWidth = MediaQuery.sizeOf(context).width;
    final view = View.of(context);
    final width = mediaWidth > 0
        ? mediaWidth
        : view.physicalSize.width / view.devicePixelRatio;
    var labelHeight = 0.0;
    for (final label in _labels) {
      final painter = TextPainter(
        text: TextSpan(
          text: label,
          style: AppTypography.tabLabel(
            AppColors.resolve(context, AppColors.primary),
            selected: true,
          ),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: math.max(1, width / 5 - 8));
      labelHeight = math.max(labelHeight, painter.height);
      painter.dispose();
    }
    return math.max(56, 40 + labelHeight);
  }
}
