import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';

/// Editable model name with a searchable Kite/Shadcn list from the backend.
class AiModelInput extends StatefulWidget {
  const AiModelInput({
    super.key,
    required this.controller,
    required this.models,
    required this.enabled,
    required this.loading,
  });
  final TextEditingController controller;
  final List<String> models;
  final bool enabled, loading;

  @override
  State<AiModelInput> createState() => _AiModelInputState();
}

class _AiModelInputState extends State<AiModelInput> {
  final _popover = ShadPopoverController();
  String _search = '';

  @override
  void didUpdateWidget(AiModelInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!widget.enabled || widget.models.isEmpty) && _popover.isOpen) {
      _popover.hide();
    }
  }

  @override
  void dispose() {
    _popover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      return ShadPopover(
        controller: _popover,
        padding: const EdgeInsets.all(KiteSpace.sm),
        popover: (context) {
          final matches = widget.models
              .where((m) => m.toLowerCase().contains(_search.toLowerCase()))
              .toList();
          return SizedBox(
            width: (constraints.maxWidth - KiteSpace.sm * 2).clamp(
              180.0,
              560.0,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ShadInput(
                  key: const ValueKey('ai-model-search'),
                  placeholder: const Text('Tìm model…'),
                  leading: const Icon(LucideIcons.search, size: 15),
                  onChanged: (v) => setState(() => _search = v),
                ),
                const SizedBox(height: KiteSpace.sm),
                if (matches.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(KiteSpace.md),
                    child: Text(
                      'Không tìm thấy model.',
                      style: KiteText.of(context).muted,
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * .35,
                    ),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final model = matches[index];
                        return ShadButton.ghost(
                          key: ValueKey('ai-model-option-$model'),
                          width: double.infinity,
                          mainAxisAlignment: MainAxisAlignment.start,
                          onPressed: () {
                            widget.controller.text = model;
                            _popover.hide();
                          },
                          child: Expanded(
                            child: Text(
                              model,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
        child: ShadInput(
          key: const ValueKey('ai-field-model'),
          controller: widget.controller,
          enabled: widget.enabled,
          maxLength: 200,
          autocorrect: false,
          enableSuggestions: false,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          placeholder: const Text('Chọn hoặc nhập tên model'),
          trailing: widget.loading
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : widget.models.isEmpty
              ? null
              : KiteTooltip(
                  message: 'Chọn model từ API',
                  child: ShadButton.ghost(
                    key: const ValueKey('ai-model-options'),
                    size: ShadButtonSize.sm,
                    padding: EdgeInsets.zero,
                    onPressed: widget.enabled
                        ? () {
                            setState(() => _search = '');
                            _popover.toggle();
                          }
                        : null,
                    child: const Icon(LucideIcons.chevronsUpDown, size: 16),
                  ),
                ),
        ),
      );
    },
  );
}
