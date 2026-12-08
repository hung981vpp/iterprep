import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

Page<void> appPage(BuildContext context, GoRouterState state, Widget child) =>
    MediaQuery.disableAnimationsOf(context)
    ? NoTransitionPage(key: state.pageKey, child: child)
    : CupertinoPage(key: state.pageKey, child: child);
