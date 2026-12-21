import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kite_ui/shadcn.dart';
import 'package:kite_ui/kite_ui.dart';

import '../../../core/network/admin_api.dart';
import '../../../core/theme/admin_theme.dart';
import '../../../shared/widgets/admin_widgets.dart';
import '../../../shared/widgets/admin_list_page.dart';
import '../../../shared/widgets/admin_scroll_view.dart';
import '../ai_settings_providers.dart';

abstract final class AiColors {
  static bool dark(BuildContext c) => AdminColors.isDark(c);
  static Color paper(BuildContext c) =>
      AdminColors.resolve(c, AdminColors.paper);
  static Color line(BuildContext c) => AdminColors.resolve(c, AdminColors.line);
  static Color muted(BuildContext c) =>
      AdminColors.resolve(c, AdminColors.muted);
  static Color accent(BuildContext c) =>
      AdminColors.resolve(c, AdminColors.primary);
}

String aiLabel(String code) =>
    const {
      'GENERATION': 'Sinh nội dung',
      'EMBEDDING': 'Embedding',
      'DRAFT': 'Bản nháp',
      'VERIFIED': 'Đã xác minh',
      'RETIRED': 'Ngừng sử dụng',
      'REVOKED': 'Đã thu hồi',
      'ACTIVE': 'Đang áp dụng',
      'READY': 'Build hoàn tất',
      'AVAILABLE': 'Đã chấp nhận index',
      'BUILDING': 'Đang xây dựng',
      'QUEUED': 'Đang chờ',
      'RUNNING': 'Đang chạy',
      'SUCCEEDED': 'Hoàn tất',
      'FAILED': 'Thất bại',
      'CANCELLED': 'Đã hủy',
      'EXPIRED': 'Hết hạn',
      'runtime_v2': 'Runtime AI v2',
      'derived_index': 'Embedding index',
      'live_compatibility': 'Tương thích live',
      'UNKNOWN': 'Chưa xác định',
      'NOT_RUN': 'Chưa kiểm tra',
      'PASS': 'Đạt kiểm tra',
      'BLOCKED': 'Bị chặn',
      'LIVE_COMPATIBILITY': 'Tương thích live',
      'SYNTHETIC_CONTRACT': 'Dữ liệu kiểm thử tổng hợp',
      'STAGED': 'Khóa đang chờ',
      'USABLE': 'Khóa còn hiệu lực',
      'COPY_ONLY': 'Chỉ tái sử dụng vector',
      'MIXED': 'Tái sử dụng và embed phần thiếu',
      'EMBED_ALL': 'Embed toàn bộ',
      'A6_LIVE_ACCEPTANCE_REQUIRED': 'Chờ nghiệm thu live A6',
      'LIVE_VERIFICATION_REQUIRED': 'Chưa có xác minh live hợp lệ',
      'LIVE_CHECK_REQUIRED': 'Cần kiểm tra live riêng',
      'POLICY_BOOTSTRAP_REQUIRED': 'Operator cần cấu hình policy trước',
      'POLICY_UNAVAILABLE': 'Policy thiếu, hết hạn hoặc bị thu hồi',
      'A6_AUTHORIZATION_REQUIRED': 'Cần cấp quyền kiểm tra ở A6',
      'synthetic_contract_only':
          'Chỉ kiểm tra hợp đồng tổng hợp; không xác minh live',
      'probe_succeeded': 'Probe hoàn tất; không phải thẩm định chất lượng AI',
      'outcome_unknown': 'Kết quả external call chưa xác định',
      'provider_failed': 'Provider không đáp ứng hợp đồng',
    }[code] ??
    code;

AdminStatusTone _aiTone(String code) => switch (code) {
  'ACTIVE' ||
  'VERIFIED' ||
  'PASS' ||
  'SUCCEEDED' ||
  'AVAILABLE' ||
  'USABLE' ||
  'LIVE_COMPATIBILITY' => AdminStatusTone.success,
  'READY' ||
  'BUILDING' ||
  'QUEUED' ||
  'RUNNING' ||
  'GENERATION' ||
  'EMBEDDING' => AdminStatusTone.info,
  'DRAFT' => AdminStatusTone.accent,
  'RETIRED' ||
  'BLOCKED' ||
  'STAGED' ||
  'SYNTHETIC_CONTRACT' => AdminStatusTone.warning,
  'FAILED' || 'REVOKED' || 'CANCELLED' || 'EXPIRED' => AdminStatusTone.error,
  _ => AdminStatusTone.neutral,
};

class AiCard extends StatelessWidget {
  const AiCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Paper(child: child);
}

class AiButton extends StatelessWidget {
  const AiButton(this.label, {super.key, this.onPressed, this.primary = false});
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  @override
  Widget build(BuildContext context) =>
      AdminButton(label, secondary: !primary, onPressed: onPressed);
}

class AiStatus extends StatelessWidget {
  const AiStatus(this.value, {super.key});
  final String value;
  @override
  Widget build(BuildContext context) {
    final normalized = value.isEmpty ? 'UNKNOWN' : value;
    return AdminStatusBadge(aiLabel(normalized), tone: _aiTone(normalized));
  }
}

class AiMeta extends StatelessWidget {
  const AiMeta(this.label, this.value, {super.key});
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AdminTypography.caption(context)
              .copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          value.isEmpty ? 'Chưa có thông tin' : value,
          style: AdminTypography.body(context),
        ),
      ],
    ),
  );
}

class AiNotice extends StatelessWidget {
  const AiNotice(this.text, {super.key, this.tone = AdminNoticeTone.info});
  final String text;
  final AdminNoticeTone tone;
  @override
  Widget build(BuildContext context) => FeedbackPanel(text, tone: tone);
}

class AiPageFrame extends ConsumerWidget {
  const AiPageFrame({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.table,
    this.footer,
    this.isForm = false,
  });
  final String title;
  final List<Widget> children, actions;
  final Widget? table, footer;
  final bool isForm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(aiAdminProvider)) {
      return const AdminPage(
        eyebrow: 'QUẢN TRỊ HỆ THỐNG · CẤU HÌNH AI',
        title: 'Quyền quản trị AI',
        children: [
          FeedbackPanel(
            'Chỉ quản trị viên được phép quản lý provider, khóa và cấu hình AI.',
            tone: AdminNoticeTone.warning,
          ),
        ],
      );
    }
    final currentPath =
        GoRouter.maybeOf(context)
            ?.routerDelegate
            .currentConfiguration
            .uri
            .path ??
        '';
    final navigation = Wrap(
      spacing: AdminSpacing.sm,
      runSpacing: AdminSpacing.sm,
      children: [
        for (final e in const {
          '/settings/ai': ('Tổng quan', LucideIcons.layoutGrid),
          '/settings/ai/providers': ('Nhà cung cấp', LucideIcons.server),
          '/settings/ai/configs': (
            'Phiên bản vận hành',
            LucideIcons.slidersHorizontal,
          ),
          '/settings/ai/indexes': ('Chỉ mục embedding', LucideIcons.database),
          '/settings/ai/jobs': ('Tra cứu tác vụ', LucideIcons.search),
        }.entries)
          AdminButton(
            e.value.$1,
            compact: true,
            secondary:
                !(currentPath == e.key ||
                    (e.key != '/settings/ai' &&
                        currentPath.startsWith('${e.key}/'))),
            leading: Icon(e.value.$2, size: 14),
            onPressed: () => context.go(e.key),
          ),
      ],
    );
    final safetyNotice = KiteTooltip(
      message: 'Activation yêu cầu signed grants, exact evidence và index đủ điều kiện. TEST không chứng minh tương thích live hoặc chất lượng ngữ nghĩa AI.',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.lockKeyhole,
            size: 15,
            color: KiteColors.of(context).mutedForeground,
          ),
          const SizedBox(width: KiteSpace.sm),
          Expanded(
            child: Text(
              'Kích hoạt cần đủ xác minh. Dữ liệu TEST không chứng minh tương thích thực tế hay chất lượng AI.',
              style: KiteText.of(context).muted.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
    );
    if (isForm) {
      return AdminPage(
        isForm: true,
        title: title,
        actions: actions,
        children: [
          navigation,
          const SizedBox(height: KiteSpace.md),
          safetyNotice,
          const SizedBox(height: KiteSpace.lg),
          ...children,
        ],
      );
    }
    if (useAdminListTable(context)) {
      if (table != null) {
        return AdminListPage(
          header: [navigation, safetyNotice],
          toolbar: actions,
          description: title,
          footer: footer,
          child: table!,
        );
      }
      return AdminScrollView(
        padding: const EdgeInsets.all(KiteSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: KiteSpace.md,
              runSpacing: KiteSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(title, style: KiteText.of(context).large),
                ...actions,
              ],
            ),
            const SizedBox(height: KiteSpace.lg),
            navigation,
            const SizedBox(height: KiteSpace.md),
            safetyNotice,
            const SizedBox(height: KiteSpace.lg),
            ...children,
          ],
        ),
      );
    }
    return AdminPage(
      eyebrow: 'ITERPREP · CẤU HÌNH AI',
      title: title,
      actions: actions,
      children: [
        navigation,
        const SizedBox(height: KiteSpace.md),
        safetyNotice,
        ...children,
      ],
    );
  }
}

class AiAsync<T> extends StatelessWidget {
  const AiAsync(
    this.value, {
    super.key,
    required this.data,
    required this.retry,
  });
  final AsyncValue<T> value;
  final Widget Function(T) data;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => value.when(
    loading: () => const AdminSkeleton(label: 'Đang tải cấu hình…'),
    error: (error, stack) => FeedbackPanel(
      error is ApiFailure && error.status == 403
          ? 'Không có quyền quản trị AI.'
          : error is ApiFailure && error.status == 503
          ? 'Dịch vụ cấu hình chưa khả dụng.'
          : errorMessage(error),
      tone: AdminNoticeTone.error,
      onRetry: retry,
    ),
    data: data,
  );
}
