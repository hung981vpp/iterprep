import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../core/theme/admin_theme.dart';

class AdminThemeSelector extends ConsumerWidget {
  const AdminThemeSelector({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brightness = ref.watch(adminBrightnessProvider);
    final (label, icon, next) = switch (brightness) {
      null => ('Giao diện: Hệ thống', Icons.contrast, Brightness.light),
      Brightness.light => (
        'Giao diện: Sáng',
        Icons.light_mode_outlined,
        Brightness.dark,
      ),
      Brightness.dark => ('Giao diện: Tối', Icons.dark_mode_outlined, null),
    };
    void change() => ref.read(adminBrightnessProvider.notifier).set(next);
    return Semantics(
      container: true,
      label: compact ? label : null,
      hint: 'Nhấn để đổi giao diện sáng, tối hoặc theo hệ thống',
      child: compact
          ? KiteTooltip(
              message: label,
              child: IconButton(onPressed: change, icon: Icon(icon, size: 18)),
            )
          : KiteButton.ghost(
              onPressed: change,
              leading: Icon(icon, size: 18),
              child: Text(label),
            ),
    );
  }
}
