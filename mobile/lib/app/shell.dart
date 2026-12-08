import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/app_theme.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;
  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    child: Column(
      children: [
        Expanded(child: shell),
        CupertinoTabBar(
          height: _tabBarHeight(context),
          currentIndex: shell.currentIndex,
          activeColor: AppColors.resolve(context, AppColors.primary),
          inactiveColor: AppColors.resolve(context, AppColors.muted),
          backgroundColor: AppColors.resolve(context, AppColors.surface),
          onTap: (index) => shell.goBranch(
            index,
            initialLocation: index == shell.currentIndex,
          ),
          items: const [
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.house),
              label: 'Trang chủ',
            ),
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.doc_checkmark),
              label: 'Đánh giá',
            ),
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.book),
              label: 'Ôn tập',
            ),
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.sparkles),
              label: 'AI Agent',
            ),
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.person),
              label: 'Cá nhân',
            ),
          ],
        ),
      ],
    ),
  );

  // Keep full-size labels when accessibility text wraps onto multiple lines.
  double _tabBarHeight(BuildContext context) {
    var labelHeight = 0.0;
    for (final label in [
      'Trang chủ',
      'Đánh giá',
      'Ôn tập',
      'AI Agent',
      'Cá nhân',
    ]) {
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
