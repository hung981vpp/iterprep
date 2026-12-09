import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'sections.dart';
import 'shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/frameworks',
    routes: [
      GoRoute(
        path: '/auth/callback',
        redirect: (context, state) => '/frameworks',
      ),
      GoRoute(path: '/login', redirect: (context, state) => '/frameworks'),
      GoRoute(path: '/', redirect: (context, state) => '/frameworks'),
      ShellRoute(
        builder: (context, state, child) =>
            AdminShell(location: state.uri.path, child: child),
        routes: adminRoutes(),
      ),
    ],
    errorBuilder: (context, state) => CupertinoPageScaffold(
      child: SafeArea(
        child: Center(
          child: CupertinoButton(
            onPressed: () => context.go('/frameworks'),
            child: const Text('Không tìm thấy trang. Về khung năng lực'),
          ),
        ),
      ),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});
