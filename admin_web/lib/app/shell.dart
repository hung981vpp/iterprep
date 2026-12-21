// Layout adapted from Colorlib Kite, MIT; see assets/third_party/kite-LICENSE.txt.
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';

import '../core/theme/admin_theme.dart';
import '../features/auth/account_provider.dart';
import '../features/auth/auth_providers.dart';
import '../shared/navigation/admin_section.dart';
import '../shared/widgets/admin_logo.dart';
import '../shared/widgets/admin_theme_selector.dart';
import '../shared/widgets/admin_widgets.dart';
import 'sections.dart';

const _sectionIcons = {
  '/overview': Icons.dashboard_outlined,
  '/frameworks': Icons.layers_outlined,
  '/skills': Icons.school_outlined,
  '/technologies': Icons.code,
  '/questions': Icons.quiz_outlined,
  '/reviews': Icons.fact_check_outlined,
  '/sources': Icons.menu_book_outlined,
  '/reports': Icons.flag_outlined,
  '/accounts': Icons.people_outline,
  '/settings': Icons.tune,
  '/audit': Icons.policy_outlined,
};

class AdminMasthead extends StatelessWidget {
  const AdminMasthead({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const AdminLogo(),
      const SizedBox(width: KiteSpace.sm),
      Expanded(
        child: Text(
          'IterPrep',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: KiteText.of(context).h4,
        ),
      ),
    ],
  );
}

class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  bool _collapsed = false;

  void _search(BuildContext context) {
    final router = GoRouter.of(context);
    final reduced = AdminMotion.resolve(context) == Duration.zero;
    showShadDialog<void>(
      context: context,
      animateIn: reduced ? const [] : null,
      animateOut: reduced ? const [] : null,
      builder: (dialogContext) => _CommandPaletteDialog(
        onNavigate: (path) {
          Navigator.of(dialogContext).pop();
          router.go(path);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = KiteColors.of(context);
    final mobile = KiteBreak.isMobile(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _search(context),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            _search(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: colors.background,
          drawer: mobile
              ? Drawer(
                  width: 280,
                  child: _Sidebar(
                    location: widget.location,
                    onNavigate: (path) {
                      Navigator.of(context).pop();
                      context.go(path);
                    },
                  ),
                )
              : null,
          bottomNavigationBar: mobile
              ? _BottomBar(location: widget.location)
              : null,
          body: SafeArea(
            child: Row(
              children: [
                if (!mobile)
                  AnimatedContainer(
                    key: const ValueKey('admin-desktop-sidebar'),
                    width: _collapsed ? 72 : 248,
                    duration: AdminMotion.resolve(context),
                    curve: Curves.easeInOut,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.card,
                        border: BorderDirectional(
                          end: BorderSide(color: colors.border),
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) => _Sidebar(
                          location: widget.location,
                          collapsed: constraints.maxWidth < 248,
                          onNavigate: (path) => context.go(path),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Column(
                    children: [
                      _TopBar(
                        location: widget.location,
                        mobile: mobile,
                        sidebarCollapsed: _collapsed,
                        onToggleSidebar: () =>
                            setState(() => _collapsed = !_collapsed),
                        onSearch: () => _search(context),
                      ),
                      Expanded(child: widget.child),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.location,
    required this.onNavigate,
    this.collapsed = false,
  });
  final String location;
  final ValueChanged<String> onNavigate;
  final bool collapsed;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = KiteText.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            collapsed ? KiteSpace.sm : KiteSpace.xl,
            KiteSpace.xl,
            collapsed ? KiteSpace.sm : KiteSpace.xl,
            KiteSpace.lg,
          ),
          child: collapsed
              ? const KiteTooltip(
                  message: 'IterPrep',
                  child: Center(child: AdminLogo()),
                )
              : const AdminMasthead(),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: KiteSpace.md),
            children: [
              for (final group in ['Content Expert', 'Admin']) ...[
                if (collapsed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: KiteSpace.sm),
                    child: group == 'Admin'
                        ? const Divider(height: 1)
                        : const SizedBox(height: 1),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      KiteSpace.md,
                      KiteSpace.sm,
                      KiteSpace.md,
                      KiteSpace.xs,
                    ),
                    child: Text(
                      group == 'Admin'
                          ? 'QUẢN TRỊ HỆ THỐNG'
                          : 'CHUYÊN GIA NỘI DUNG',
                      style: t.muted.copyWith(
                        fontSize: 10,
                        letterSpacing: .8,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                for (final section in adminSections.where(
                  (s) => s.group == group,
                ))
                  _NavTile(
                    section: section,
                    collapsed: collapsed,
                    active:
                        location == section.path ||
                        location.startsWith('${section.path}/'),
                    onPressed: () => onNavigate(section.path),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.section,
    required this.active,
    required this.onPressed,
    this.collapsed = false,
  });
  final AdminSection section;
  final bool active;
  final VoidCallback onPressed;
  final bool collapsed;
  @override
  Widget build(BuildContext context) {
    final c = KiteColors.of(context);
    final t = KiteText.of(context);
    final icon = Icon(
      _sectionIcons[section.path],
      size: 18,
      color: active ? c.foreground : c.mutedForeground,
    );
    final tile = Semantics(
      container: true,
      button: true,
      selected: active,
      label: collapsed ? section.title : null,
      child: Padding(
        key: ValueKey('admin-nav-${section.path}'),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: active ? c.accent : Colors.transparent,
          animationDuration: AdminMotion.resolve(context),
          borderRadius: KiteRadius.allSm,
          child: InkWell(
            borderRadius: KiteRadius.allSm,
            onTap: onPressed,
            child: collapsed
                ? SizedBox(height: 40, child: Center(child: icon))
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KiteSpace.md,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        icon,
                        const SizedBox(width: KiteSpace.md),
                        Expanded(
                          child: Text(
                            section.title,
                            style: t.small.copyWith(
                              color: active ? c.foreground : c.mutedForeground,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
    return collapsed ? KiteTooltip(message: section.title, child: tile) : tile;
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.location,
    required this.mobile,
    required this.onSearch,
    required this.sidebarCollapsed,
    required this.onToggleSidebar,
  });
  final String location;
  final bool mobile;
  final VoidCallback onSearch;
  final bool sidebarCollapsed;
  final VoidCallback onToggleSidebar;
  @override
  Widget build(BuildContext context) {
    final c = KiteColors.of(context);
    final fullControls =
        KiteBreak.isDesktop(context) &&
        MediaQuery.textScalerOf(context).scale(14) <= 18;
    final matches =
        adminSections
            .where(
              (s) => location == s.path || location.startsWith('${s.path}/'),
            )
            .toList()
          ..sort((a, b) => b.path.length.compareTo(a.path.length));
    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: EdgeInsets.symmetric(
        horizontal: mobile ? KiteSpace.sm : KiteSpace.xl,
        vertical: KiteSpace.xs,
      ),
      decoration: BoxDecoration(
        color: c.card,
        border: BorderDirectional(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          if (!mobile) ...[
            Semantics(
              container: true,
              button: true,
              toggled: !sidebarCollapsed,
              label: sidebarCollapsed ? 'Mở rộng menu' : 'Thu gọn menu',
              child: KiteTooltip(
                message: sidebarCollapsed ? 'Mở rộng menu' : 'Thu gọn menu',
                child: IconButton(
                  key: const ValueKey('admin-sidebar-toggle'),
                  onPressed: onToggleSidebar,
                  icon: Icon(
                    sidebarCollapsed ? Icons.chevron_right : Icons.chevron_left,
                    size: 20,
                  ),
                ),
              ),
            ),
            const SizedBox(width: KiteSpace.md),
          ],
          if (mobile)
            Builder(
              builder: (context) => KiteButton.ghost(
                onPressed: () => Scaffold.of(context).openDrawer(),
                leading: const Icon(Icons.menu, size: 18),
                child: const Text('Menu'),
              ),
            ),
          if (!mobile)
            Expanded(
              child: Text(
                matches.isEmpty ? 'IterPrep' : matches.first.title,
                style: KiteText.of(context).large,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            )
          else
            const Spacer(),
          if (fullControls)
            KiteButton.outline(
              onPressed: onSearch,
              leading: const Icon(Icons.search, size: 16),
              child: const Text('Chuyển nhanh     Ctrl K'),
            )
          else
            KiteTooltip(
              message: 'Chuyển nhanh',
              child: IconButton(
                onPressed: onSearch,
                icon: const Icon(Icons.search, size: 18),
              ),
            ),
          const SizedBox(width: KiteSpace.sm),
          const AdminThemeSelector(
            key: ValueKey('admin-theme-selector'),
            compact: true,
          ),
          const SizedBox(width: KiteSpace.sm),
          const _AccountMenu(),
        ],
      ),
    );
  }
}

class _AccountMenu extends ConsumerWidget {
  const _AccountMenu();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(adminAccountProvider).asData?.value;
    final action = ref.watch(authActionProvider);
    final t = KiteText.of(context);
    final name = account?.name ?? 'Tài khoản';
    final roles = account == null
        ? 'Đang kiểm tra quyền'
        : [
            if (account.roles.contains('admin')) 'Admin',
            if (account.roles.contains('expert')) 'Content Expert',
          ].join(' · ');
    Widget identity() => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: t.small,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          roles,
          style: t.muted.copyWith(fontSize: 11),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    return KiteMenu(
      header: identity(),
      items: [
        KiteMenuItem(
          label: 'Kiểm tra quyền',
          icon: Icons.verified_user_outlined,
          onPressed: () => ref.invalidate(adminAccountProvider),
        ),
        const KiteMenuItem.separator(),
        KiteMenuItem(
          label: 'Đăng xuất',
          icon: Icons.logout,
          destructive: true,
          onPressed: action.busy
              ? null
              : () async {
                  if (await confirmAction(
                        context,
                        'Đăng xuất khỏi IterPrep?',
                        'Bạn sẽ quay về màn hình đăng nhập. Những thay đổi chưa lưu sẽ không được giữ lại.',
                        confirmLabel: 'Đăng xuất',
                        destructive: false,
                        icon: Icons.logout_rounded,
                      ) &&
                      context.mounted) {
                    ref.read(authActionProvider.notifier).signOut();
                  }
                },
        ),
      ],
      trigger: (context, open) => Semantics(
        button: true,
        label: 'Menu tài khoản',
        child: InkWell(
          key: const ValueKey('admin-account-menu'),
          onTap: open,
          borderRadius: KiteRadius.allSm,
          child: Padding(
            padding: const EdgeInsets.all(KiteSpace.sm),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KiteAvatar(name: name, size: 28),
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 16,
                  color: KiteColors.of(context).mutedForeground,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.location});
  final String location;
  @override
  Widget build(BuildContext context) {
    final items = adminSections
        .where(
          (s) => [
            '/overview',
            '/questions',
            '/reviews',
            '/settings',
          ].contains(s.path),
        )
        .toList();
    var index = items.indexWhere(
      (s) => location == s.path || location.startsWith('${s.path}/'),
    );
    if (index < 0) index = 0;
    return NavigationBar(
      backgroundColor: KiteColors.of(context).card,
      selectedIndex: index,
      onDestinationSelected: (i) => context.go(items[i].path),
      destinations: [
        for (final s in items)
          NavigationDestination(
            icon: Icon(_sectionIcons[s.path], size: 20),
            label: s.title,
          ),
      ],
    );
  }
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog({required this.onNavigate});
  final ValueChanged<String> onNavigate;
  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<_CommandPaletteDialog> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<AdminSection> get _results {
    final q = _query.text.trim().toLowerCase();
    if (q.isEmpty) return adminSections;
    int rank(AdminSection section) {
      if (section.title.toLowerCase().startsWith(q)) return 0;
      if (section.title.toLowerCase().contains(q)) return 1;
      if (section.path.toLowerCase().contains(q)) return 2;
      return 3;
    }

    final matches = adminSections
        .where(
          (s) => '${s.title} ${s.path} ${s.group} ${s.description}'
              .toLowerCase()
              .contains(q),
        )
        .toList();
    matches.sort((a, b) {
      final priority = rank(a).compareTo(rank(b));
      return priority != 0
          ? priority
          : adminSections.indexOf(a).compareTo(adminSections.indexOf(b));
    });
    return matches;
  }

  @override
  Widget build(BuildContext context) => ShadDialog(
    key: const ValueKey('admin-command-palette'),
    title: const Text('Chuyển nhanh không gian quản trị'),
    description: const Text('Gõ tên mục, sau đó nhấn Enter để mở.'),
    child: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KiteInput(
            key: const ValueKey('admin-command-input'),
            controller: _query,
            focusNode: _focus,
            placeholder: 'Tìm mục quản trị…',
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (_results.isNotEmpty) widget.onNavigate(_results.first.path);
            },
          ),
          const SizedBox(height: KiteSpace.md),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .45,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_results.isEmpty)
                    const KiteAlert(title: 'Không tìm thấy mục phù hợp.'),
                  for (final s in _results)
                    KiteButton.ghost(
                      onPressed: () => widget.onNavigate(s.path),
                      leading: Icon(_sectionIcons[s.path], size: 16),
                      child: Text(s.title),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
