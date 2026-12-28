import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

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
    // Glass labels are single-line. Retain wrapping labels at large text sizes.
    if (MediaQuery.textScalerOf(context).scale(11) > 16) {
      return _largeTextLayout(context, hideTabs: hideTabs);
    }
    final selected = AppColors.resolve(context, AppColors.tabSelected);
    final unselected = AppColors.resolve(context, AppColors.tabUnselected);
    const barHeight = 64.0;
    return GlassScaffold(
      backgroundColor: AppColors.resolve(context, AppColors.background),
      edgeFade: false,
      // The chat page owns keyboard resizing. Resizing this outer scaffold too
      // would subtract the same inset twice because its MediaQuery is restored below.
      resizeToAvoidBottomInset: assistant ? false : null,
      body: MediaQuery(
        data: media.copyWith(
          padding: media.padding.copyWith(
            // Do not briefly enlarge the transcript when the tabs disappear
            // before the IME has grown past their reserved space.
            bottom: assistant
                ? math.max(
                    0,
                    media.viewPadding.bottom +
                        barHeight +
                        24 -
                        media.viewInsets.bottom,
                  )
                : media.padding.bottom + barHeight + 24,
          ),
        ),
        child: shell,
      ),
      bottomBar: hideTabs
          ? null
          : GlassTabBar.bottom(
              key: const ValueKey('main-glass-tabs'),
              selectedIndex: shell.currentIndex,
              onTabSelected: _select,
              quality: GlassQuality.standard,
              backgroundQuality: GlassQuality.standard,
              horizontalPadding: 16,
              verticalPadding: 12,
              barHeight: barHeight,
              iconSize: 24,
              selectedIconColor: selected,
              selectedLabelColor: selected,
              unselectedIconColor: unselected,
              unselectedLabelColor: unselected,
              indicatorColor: AppColors.resolve(
                context,
                AppColors.tabIndicator,
              ),
              selectedLabelStyle: AppTypography.tabLabel(
                selected,
                selected: true,
              ),
              unselectedLabelStyle: AppTypography.tabLabel(unselected),
              glowOpacity: 0,
              tabs: [
                for (var index = 0; index < _labels.length; index++)
                  GlassTab(
                    icon: Icon(_icons[index]),
                    activeIcon: Icon(_activeIcons[index]),
                    label: _labels[index],
                    semanticLabel: _labels[index],
                  ),
              ],
            ),
    );
  }

  Widget _largeTextLayout(
    BuildContext context, {
    required bool hideTabs,
  }) => CupertinoPageScaffold(
    resizeToAvoidBottomInset: shell.currentIndex != 3,
    child: Column(
      children: [
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            // The separate tab row already owns the bottom system safe area.
            removeBottom: shell.currentIndex == 3,
            child: shell,
          ),
        ),
        if (hideTabs)
          SizedBox(
            height: math.max(
              0,
              _tabBarHeight(context) +
                  MediaQuery.viewPaddingOf(context).bottom -
                  MediaQuery.viewInsetsOf(context).bottom,
            ),
          ),
        if (!hideTabs)
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: AppColors.resolve(context, AppColors.line),
                ),
              ),
            ),
            child: CupertinoTabBar(
              key: const ValueKey('main-accessible-tabs'),
              height: _tabBarHeight(context),
              currentIndex: shell.currentIndex,
              activeColor: AppColors.resolve(context, AppColors.tabSelected),
              inactiveColor: AppColors.resolve(
                context,
                AppColors.tabUnselected,
              ),
              backgroundColor: AppColors.resolve(context, AppColors.surface),
              border: const Border(),
              onTap: _select,
              items: [
                for (var index = 0; index < _labels.length; index++)
                  BottomNavigationBarItem(
                    icon: Icon(_icons[index]),
                    label: _labels[index],
                  ),
              ],
            ),
          ),
      ],
    ),
  );

  // Keep full-size labels when accessibility text wraps onto multiple lines.
  double _tabBarHeight(BuildContext context) {
    var labelHeight = 0.0;
    for (final label in _labels) {
      final painter = TextPainter(
        text: TextSpan(
          text: label,
          style: CupertinoTheme.of(context).textTheme.tabLabelTextStyle,
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: MediaQuery.sizeOf(context).width / 5);
      labelHeight = math.max(labelHeight, painter.height);
      painter.dispose();
    }
    return math.max(56, 36 + labelHeight);
  }
}
