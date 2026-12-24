import 'package:go_router/go_router.dart';

import '../../../shared/navigation/admin_section.dart';
import '../../../shared/navigation/admin_detail_page.dart';
import '../../ai_settings/presentation/ai_screens.dart';
import '../../ai_settings/presentation/ai_editor_screen.dart';

const settingsSection = AdminSection(
  '/settings',
  'Cấu hình',
  'Admin',
  'Quản lý phiên bản cấu hình vận hành và đo lường được phép.',
);
GoRoute settingsRoute() => GoRoute(
  path: '/settings',
  redirect: (context, state) =>
      state.uri.path == '/settings' ? '/settings/ai' : null,
  routes: [
    GoRoute(
      path: 'ai',
      builder: (context, state) => const AiOverviewScreen(),
      routes: [
        GoRoute(
          path: 'providers',
          builder: (context, state) => AiListScreen(
            key: state.pageKey,
            resource: 'providers',
            initialPurpose: state.uri.queryParameters['purpose'],
          ),
          routes: [
            GoRoute(
              path: 'new',
              builder: (context, state) => AiEditorScreen(
                mode: 'create-provider',
                purpose: state.uri.queryParameters['purpose'] == 'EMBEDDING'
                    ? 'EMBEDDING'
                    : 'GENERATION',
              ),
            ),
            GoRoute(
              path: ':id',
              pageBuilder: (context, state) => adminDetailPage(
                state,
                AiDetailScreen(
                  resource: 'providers',
                  id: state.pathParameters['id']!,
                ),
              ),
            ),
          ],
        ),
        GoRoute(
          path: 'configs',
          builder: (context, state) => const AiListScreen(resource: 'configs'),
          routes: [
            GoRoute(
              path: 'new',
              builder: (context, state) =>
                  const AiEditorScreen(mode: 'create-config'),
            ),
            GoRoute(
              path: ':id',
              pageBuilder: (context, state) => adminDetailPage(
                state,
                AiDetailScreen(
                  resource: 'configs',
                  id: state.pathParameters['id']!,
                ),
              ),
            ),
          ],
        ),
        GoRoute(
          path: 'indexes',
          builder: (context, state) => const AiListScreen(resource: 'indexes'),
          routes: [
            GoRoute(
              path: ':id',
              pageBuilder: (context, state) => adminDetailPage(
                state,
                AiDetailScreen(
                  resource: 'indexes',
                  id: state.pathParameters['id']!,
                ),
              ),
            ),
          ],
        ),
        GoRoute(
          path: 'reindex',
          builder: (context, state) => const AiEditorScreen(mode: 'build'),
        ),
        GoRoute(
          path: 'jobs',
          builder: (context, state) => const AiJobLookupScreen(),
          routes: [
            GoRoute(
              path: ':id',
              pageBuilder: (context, state) => adminDetailPage(
                state,
                AiDetailScreen(
                  resource: 'jobs',
                  id: state.pathParameters['id']!,
                ),
              ),
            ),
          ],
        ),
        GoRoute(
          path: 'builds/:id',
          pageBuilder: (context, state) => adminDetailPage(
            state,
            AiDetailScreen(resource: 'builds', id: state.pathParameters['id']!),
          ),
        ),
      ],
    ),
  ],
);
