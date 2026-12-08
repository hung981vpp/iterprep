import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/admin_theme.dart';
import 'sections.dart';

class AdminShell extends StatelessWidget {
  const AdminShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;
  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 900) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'TRẮC NGHIỆM 247',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      CupertinoButton(
                        onPressed: () => _showNavigation(context),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.bars, size: 20),
                            SizedBox(width: 8),
                            Text('Menu'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: child),
              ],
            );
          }
          return Row(
            children: [
              Container(
                width: 264,
                decoration: const BoxDecoration(
                  color: AdminColors.paper,
                  border: Border(right: BorderSide(color: AdminColors.line)),
                ),
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    const Text(
                      'TRẮC NGHIỆM\n247',
                      style: TextStyle(
                        fontFamily: 'Lora',
                        fontSize: 26,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Khung Web quản trị',
                      style: TextStyle(fontSize: 12, color: AdminColors.muted),
                    ),
                    for (final group in ['Content Expert', 'Admin']) ...[
                      const SizedBox(height: 28),
                      Text(
                        group.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 11,
                          letterSpacing: 1,
                          color: AdminColors.muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final section in adminSections.where(
                        (s) => s.group == group,
                      ))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: CupertinoButton(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 14,
                            ),
                            color: location == section.path
                                ? AdminColors.background
                                : null,
                            onPressed: () => context.go(section.path),
                            child: Text(
                              section.title,
                              style: TextStyle(
                                fontSize: 14,
                                color: location == section.path
                                    ? AdminColors.primary
                                    : AdminColors.ink,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              Expanded(child: child),
            ],
          );
        },
      ),
    ),
  );

  void _showNavigation(BuildContext context) => showCupertinoModalPopup<void>(
    context: context,
    builder: (popupContext) => CupertinoActionSheet(
      title: const Text('Điều hướng khung quản trị'),
      actions: adminSections
          .map(
            (section) => CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(popupContext);
                context.go(section.path);
              },
              child: Text('${section.title} · ${section.group}'),
            ),
          )
          .toList(),
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(popupContext),
        child: const Text('Đóng'),
      ),
    ),
  );
}
