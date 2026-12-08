import 'package:go_router/go_router.dart';

import '../widgets/section_placeholder.dart';
import 'admin_section.dart';

/// A placeholder route is replaced by its owning feature as it is implemented.
GoRoute sectionRoute(AdminSection section) => GoRoute(
  path: section.path,
  pageBuilder: (context, state) => NoTransitionPage(
    key: state.pageKey,
    child: SectionPlaceholder(section: section),
  ),
);
