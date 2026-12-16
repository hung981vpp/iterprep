import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/admin_theme.dart';

/// System / light / dark switch, available to every signed-in role and to the
/// sign-in and permission screens.
///
/// Each tap advances to the next mode. It deliberately opens no sheet: the
/// access gate sits above the router's Navigator (and replaces it while signed
/// out), so a modal route is not available there.
class AdminThemeSelector extends ConsumerWidget {
  const AdminThemeSelector({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brightness = ref.watch(adminBrightnessProvider);
    final (label, icon, next) = switch (brightness) {
      null => (
        'Giao diện: Hệ thống',
        CupertinoIcons.circle_lefthalf_fill,
        Brightness.light,
      ),
      Brightness.light => (
        'Giao diện: Sáng',
        CupertinoIcons.sun_max,
        Brightness.dark,
      ),
      Brightness.dark => ('Giao diện: Tối', CupertinoIcons.moon_stars, null),
    };
    final color = AdminColors.resolve(context, AdminColors.primary);
    return Semantics(
      hint: 'Nhấn để đổi giao diện sáng, tối hoặc theo hệ thống',
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        onPressed: () => ref.read(adminBrightnessProvider.notifier).set(next),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: AdminTypography.caption(context)
                    .copyWith(fontWeight: FontWeight.w600, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
