import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import 'admin_widgets.dart';

/// Shared composition for authoring pages; commands and form state stay in features.
class AdminEditorPage extends StatelessWidget {
  const AdminEditorPage({
    super.key,
    required this.title,
    required this.children,
    required this.summary,
    this.subtitle,
    this.actions = const [],
    this.notes = const [],
    this.icon = LucideIcons.pencil,
    this.preview,
  });

  final String title, summary;
  final String? subtitle;
  final List<Widget> children, actions;
  final List<String> notes;
  final IconData icon;
  final Widget? preview;

  @override
  Widget build(BuildContext context) => AdminPage(
    isForm: true,
    maxWidth: double.infinity,
    title: title,
    subtitle: subtitle,
    actions: actions,
    children: [
      LayoutBuilder(
        builder: (context, box) {
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          );
          final guide = KiteCard(
            key: const ValueKey('admin-editor-guide'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: KiteColors.of(context).muted,
                      borderRadius: KiteRadius.allMd,
                    ),
                    child: Icon(
                      icon,
                      size: 20,
                      color: KiteColors.of(context).foreground,
                    ),
                  ),
                ),
                const SizedBox(height: KiteSpace.lg),
                Text('Thông tin cần biết', style: KiteText.of(context).large),
                const SizedBox(height: KiteSpace.sm),
                Text(
                  summary,
                  style: KiteText.of(context).muted.copyWith(height: 1.6),
                ),
                if (preview != null) ...[
                  const SizedBox(height: KiteSpace.xl),
                  preview!,
                ],
                if (notes.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: KiteSpace.lg),
                    child: Divider(
                      height: 1,
                      color: KiteColors.of(context).border,
                    ),
                  ),
                  for (var i = 0; i < notes.length; i++) ...[
                    if (i > 0) const SizedBox(height: KiteSpace.md),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Icon(
                            LucideIcons.info,
                            size: 14,
                            color: KiteColors.of(context).mutedForeground,
                          ),
                        ),
                        const SizedBox(width: KiteSpace.sm),
                        Expanded(
                          child: Text(
                            notes[i],
                            style: KiteText.of(context).muted
                                .copyWith(height: 1.6),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          );
          if (box.maxWidth < 1400 ||
              MediaQuery.textScalerOf(context).scale(14) > 19) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                content,
                const SizedBox(height: KiteSpace.lg),
                guide,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: content),
              const SizedBox(width: KiteSpace.xl),
              SizedBox(width: 280, child: guide),
            ],
          );
        },
      ),
    ],
  );
}

/// A quiet footer that consistently separates form fields from commit actions.
class AdminEditorActions extends StatelessWidget {
  const AdminEditorActions({super.key, required this.children, this.note});
  final List<Widget> children;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KiteSpace.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: KiteColors.of(context).border),
        const SizedBox(height: KiteSpace.lg),
        if (note != null) ...[
          Text(note!, style: KiteText.of(context).muted),
          const SizedBox(height: KiteSpace.lg),
        ],
        Wrap(
          alignment: WrapAlignment.end,
          spacing: KiteSpace.sm,
          runSpacing: KiteSpace.sm,
          children: children,
        ),
      ],
    ),
  );
}
