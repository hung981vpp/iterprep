import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/overview/section_screen.dart';
import 'sections.dart';
import 'shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/overview',
    routes: [
      GoRoute(path: '/', redirect: (context, state) => '/overview'),
      ShellRoute(
        builder: (context, state, child) =>
            AdminShell(location: state.uri.path, child: child),
        routes: [
          for (final section in adminSections)
            GoRoute(
              path: section.path,
              pageBuilder: (context, state) => NoTransitionPage(
                key: state.pageKey,
                child: SectionScreen(section: section),
              ),
            ),
        ],
      ),
    ],
    errorBuilder: (context, state) => CupertinoPageScaffold(
      child: SafeArea(
        child: Center(
          child: CupertinoButton(
            onPressed: () => context.go('/overview'),
            child: const Text('Không tìm thấy trang. Về tổng quan'),
          ),
        ),
      ),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});
