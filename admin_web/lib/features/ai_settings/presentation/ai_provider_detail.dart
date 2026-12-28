import 'package:kite_ui/kite_ui.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/admin_widgets.dart';
import '../domain/ai_models.dart';
import 'ai_widgets.dart';

/// Connection details first; operator metadata and controls stay available on demand.
class AiProviderDetail extends StatelessWidget {
  const AiProviderDetail({
    super.key,
    required this.item,
    required this.busy,
    required this.onEdit,
    required this.onRefresh,
    required this.onRetire,
    required this.onRevoke,
    required this.advanced,
    this.setupAction,
  });
  final AiRecord item;
  final bool busy;
  final VoidCallback onEdit, onRefresh, onRetire, onRevoke;
  final Widget advanced;
  final Widget? setupAction;

  @override
  Widget build(BuildContext context) {
    final retired = ['RETIRED', 'REVOKED'].contains(item.status);
    final revoked = item.text('credential_state') == 'REVOKED';
    final verified =
        item.status == 'VERIFIED' &&
        item.fields['verification_ref'] is Map &&
        [
          'VERIFIED_TEST',
          'LIVE_COMPATIBILITY',
        ].contains(item.text('capabilities'));
    final protocol = switch (item.text('adapter')) {
      'OPENAI_CHAT_COMPLETIONS_V1' => 'Chat Completions',
      'OPENAI_RESPONSES_V1' => 'Responses API',
      'OPENAI_EMBEDDINGS_V1' => 'Embeddings API',
      _ => 'Chưa có thông tin',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Kết nối AI', style: KiteText.of(context).h3)),
            KiteTooltip(
              message: 'Tải lại trạng thái',
              child: ShadIconButton.ghost(
                key: const ValueKey('ai-provider-refresh'),
                icon: const Icon(LucideIcons.refreshCw, size: 16),
                onPressed: busy ? null : onRefresh,
              ),
            ),
            KiteMenu(
              items: [
                KiteMenuItem(
                  label: 'Ngừng dùng dịch vụ AI',
                  icon: LucideIcons.archive,
                  onPressed: busy || retired ? null : onRetire,
                ),
                KiteMenuItem(
                  label: 'Thu hồi khóa truy cập',
                  icon: LucideIcons.keyRound,
                  destructive: true,
                  onPressed: busy || revoked ? null : onRevoke,
                ),
              ],
              trigger: (context, open) => KiteTooltip(
                message: 'Thao tác khác',
                child: ShadIconButton.ghost(
                  key: const ValueKey('ai-provider-more'),
                  icon: const Icon(LucideIcons.ellipsis, size: 16),
                  onPressed: busy ? null : open,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: KiteSpace.lg),
        AiCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: KiteSpace.sm,
                runSpacing: KiteSpace.sm,
                children: [
                  AiStatus(item.text('purpose')),
                  if (item.text('data_scope') == 'TEST') const AiStatus('TEST'),
                ],
              ),
              const SizedBox(height: KiteSpace.md),
              SelectableText(
                item.text('model'),
                style: KiteText.of(context).h4,
              ),
              const SizedBox(height: KiteSpace.xs),
              Text(
                'Phiên bản ${item.number('version')}',
                style: KiteText.of(context).muted,
              ),
              const SizedBox(height: KiteSpace.lg),
              AiMeta('Địa chỉ API', item.text('base_url')),
              AiMeta('Giao thức', protocol),
              AiMeta(
                'API key',
                revoked
                    ? 'Đã thu hồi'
                    : item.flag('credential_configured')
                    ? 'Đã lưu · ••••••••'
                    : 'Chưa có khóa',
              ),
              const SizedBox(height: KiteSpace.md),
              if (setupAction != null) ...[
                setupAction!,
                const SizedBox(height: KiteSpace.md),
              ],
              Wrap(
                spacing: KiteSpace.sm,
                runSpacing: KiteSpace.sm,
                children: [
                  AdminButton(
                    retired || revoked
                        ? 'Tạo phiên bản mới'
                        : 'Chỉnh sửa kết nối',
                    compact: true,
                    secondary: setupAction != null,
                    leading: const Icon(LucideIcons.pencil, size: 15),
                    // Preserve the existing revision-creation action; it never
                    // changes this record or restores a revoked credential.
                    onPressed: busy ? null : onEdit,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: KiteSpace.lg),
        Container(
          padding: const EdgeInsets.all(KiteSpace.lg),
          decoration: BoxDecoration(
            color: KiteColors.of(context).muted,
            borderRadius: KiteRadius.allMd,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                retired || revoked
                    ? LucideIcons.circlePause
                    : verified
                    ? LucideIcons.circleCheck
                    : LucideIcons.circleDashed,
                size: 19,
                color: KiteColors.of(context).mutedForeground,
              ),
              const SizedBox(width: KiteSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      retired
                          ? 'Dịch vụ đã ngừng sử dụng'
                          : revoked
                          ? 'Khóa đã bị thu hồi'
                          : verified
                          ? item.text('data_scope') == 'TEST'
                                ? 'Đã xác minh trong thử nghiệm'
                                : 'Đã xác minh dịch vụ'
                          : 'Đã lưu kết nối',
                      style: KiteText.of(context).small
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: KiteSpace.xs),
                    Text(
                      retired || revoked
                          ? 'Các dữ liệu đã tạo vẫn được giữ nguyên.'
                          : verified
                          ? item.flag('enabled_for_app')
                                ? 'Dịch vụ đang được dùng trong ứng dụng.'
                                : 'Đã xác minh API; chưa được bật trong ứng dụng.'
                          : 'Cần hoàn tất kiểm tra trước khi dùng trong ứng dụng.',
                      style: KiteText.of(context).muted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: KiteSpace.lg),
        ShadAccordion<String>(
          maintainState: false,
          children: [
            ShadAccordionItem<String>(
              value: 'operations',
              title: const Text('Kiểm tra và vận hành nâng cao'),
              child: advanced,
            ),
            ShadAccordionItem<String>(
              value: 'technical',
              title: const Text('Thông tin kỹ thuật'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AiMeta('Mã dịch vụ', item.id),
                  AiMeta('Mã khóa truy cập', item.text('credential_id')),
                  AiMeta('Nhóm phiên bản', item.text('provider_key')),
                  AiMeta(
                    'Mã kiểm tra cấu hình',
                    item.text('config_fingerprint'),
                  ),
                  AiMeta('Cấu hình giao thức', item.text('profile')),
                  AiMeta('Trạng thái lưu trữ', aiLabel(item.status)),
                  AiMeta('Ngày tạo', item.text('created_at')),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
