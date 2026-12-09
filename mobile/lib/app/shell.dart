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
    // Glass labels are single-line. Retain wrapping labels at large text sizes.
    if (MediaQuery.textScalerOf(context).scale(11) > 16) {
      return _largeTextLayout(context);
    }
    final primary = AppColors.resolve(context, AppColors.primary);
    final muted = AppColors.resolve(context, AppColors.muted);
    const barHeight = 64.0;
    final media = MediaQuery.of(context);
    return GlassScaffold(
      backgroundColor: AppColors.resolve(context, AppColors.background),
      edgeFade: false,
      body: MediaQuery(
        data: media.copyWith(
          padding: media.padding.copyWith(
            bottom: media.padding.bottom + barHeight + 24,
          ),
        ),
        child: shell,
      ),
      bottomBar: GlassTabBar.bottom(
        key: const ValueKey('main-glass-tabs'),
        selectedIndex: shell.currentIndex,
        onTabSelected: _select,
        quality: GlassQuality.standard,
        backgroundQuality: GlassQuality.standard,
        horizontalPadding: 16,
        verticalPadding: 12,
        barHeight: barHeight,
        iconSize: 24,
        selectedIconColor: primary,
        selectedLabelColor: primary,
        unselectedIconColor: muted,
        unselectedLabelColor: muted,
        indicatorColor: AppColors.resolve(context, AppColors.tint),
        selectedLabelStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 11,
        ),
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

  Widget _largeTextLayout(BuildContext context) => CupertinoPageScaffold(
    child: Column(
      children: [
        Expanded(child: shell),
        CupertinoTabBar(
          key: const ValueKey('main-accessible-tabs'),
          height: _tabBarHeight(context),
          currentIndex: shell.currentIndex,
          activeColor: AppColors.resolve(context, AppColors.primary),
          inactiveColor: AppColors.resolve(context, AppColors.muted),
          backgroundColor: AppColors.resolve(context, AppColors.surface),
          onTap: _select,
          items: [
            for (var index = 0; index < _labels.length; index++)
              BottomNavigationBarItem(
                icon: Icon(_icons[index]),
                label: _labels[index],
              ),
          ],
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
