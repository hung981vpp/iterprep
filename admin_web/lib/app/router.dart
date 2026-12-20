import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';

import '../core/theme/admin_theme.dart';
import '../shared/widgets/admin_widgets.dart';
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
    errorBuilder: (context, state) => Scaffold(
      backgroundColor: AdminColors.resolve(context, AdminColors.background),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(AdminSpacing.xxl),
              child: Paper(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      LucideIcons.compass,
                      size: 28,
                      color: AdminColors.resolve(context, AdminColors.primary),
                    ),
                    const SizedBox(height: AdminSpacing.md),
                    Text(
                      'Không tìm thấy đường dẫn yêu cầu',
                      style: AdminTypography.cardTitle(context),
                    ),
                    const SizedBox(height: AdminSpacing.sm),
                    Text(
                      'Trang bạn mở không tồn tại hoặc đã thay đổi trong không gian quản trị.',
                      style: AdminTypography.caption(context),
                    ),
                    const SizedBox(height: AdminSpacing.xl),
                    AdminButton(
                      'Không tìm thấy trang. Về khung năng lực',
                      onPressed: () => context.go('/frameworks'),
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
  ref.onDispose(router.dispose);
  return router;
});
