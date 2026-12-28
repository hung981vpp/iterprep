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
      'security_id': 'Bộ quy tắc bảo mật',
      'test_budget_id': 'Ngân sách kiểm tra',
      'ingestion_budget_id': 'Ngân sách nhập tài liệu',
      'execution_budget_id': 'Ngân sách vận hành AI',
      'generation': 'Tạo nội dung',
      'embedding': 'Tìm kiếm ngữ nghĩa',
      'TEST': 'Thử nghiệm mô phỏng',
      'OPERATIONAL': 'Vận hành thực tế',
      'GENERATION': 'Tạo nội dung',
      'EMBEDDING': 'Tìm kiếm ngữ nghĩa',
      'DRAFT': 'Bản nháp',
      'VERIFIED': 'Đã xác minh',
      'RETIRED': 'Ngừng sử dụng',
      'REVOKED': 'Đã thu hồi',
      'ACTIVE': 'Đang áp dụng',
      'READY': 'Đã tạo xong',
      'AVAILABLE': 'Đã duyệt dữ liệu tìm kiếm',
      'BUILDING': 'Đang xây dựng',
      'QUEUED': 'Đang chờ',
      'RUNNING': 'Đang chạy',
      'SUCCEEDED': 'Hoàn tất',
      'FAILED': 'Thất bại',
      'CANCELLED': 'Đã hủy',
      'EXPIRED': 'Hết hạn',
      'runtime_v2': 'Bộ xử lý AI phiên bản 2',
      'derived_index': 'Dữ liệu tìm kiếm ngữ nghĩa',
      'live_compatibility': 'Tương thích với dịch vụ thật',
      'UNKNOWN': 'Chưa xác định',
      'NOT_RUN': 'Chưa kiểm tra',
      'PASS': 'Đạt kiểm tra',
      'BLOCKED': 'Bị chặn',
      'LIVE_COMPATIBILITY': 'Tương thích với dịch vụ thật',
      'SYNTHETIC_CONTRACT': 'Dữ liệu thử nghiệm mô phỏng',
      'STAGED': 'Khóa đang chờ',
      'USABLE': 'Khóa còn hiệu lực',
      'COPY_ONLY': 'Chỉ dùng lại dữ liệu tìm kiếm đã có',
      'MIXED': 'Dùng lại dữ liệu đã có và xử lý phần còn thiếu',
      'EMBED_ALL': 'Xử lý lại toàn bộ văn bản',
      'A6_LIVE_ACCEPTANCE_REQUIRED':
          'Chờ kiểm tra với dịch vụ thật trước khi vận hành',
      'LIVE_VERIFICATION_REQUIRED': 'Chưa có xác nhận hợp lệ từ dịch vụ thật',
      'LIVE_CHECK_REQUIRED': 'Cần kiểm tra riêng với dịch vụ thật',
      'POLICY_BOOTSTRAP_REQUIRED': 'Người vận hành cần thiết lập quy tắc trước',
      'POLICY_UNAVAILABLE':
          'Quy tắc sử dụng chưa có, đã hết hạn hoặc bị thu hồi',
      'A6_AUTHORIZATION_REQUIRED': 'Cần người vận hành cấp phép kiểm tra',
      'synthetic_contract_only':
          'Chỉ kiểm tra bằng dữ liệu mô phỏng, chưa xác nhận dịch vụ thật',
      'probe_succeeded':
          'Đã kiểm tra xong; chưa đánh giá chất lượng nội dung AI',
      'outcome_unknown': 'Chưa rõ kết quả yêu cầu đã gửi tới dịch vụ bên ngoài',
      'provider_failed': 'Dịch vụ AI chưa đáp ứng yêu cầu của hệ thống',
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
            'Chỉ quản trị viên được quản lý nhà cung cấp, khóa truy cập và cấu hình AI.',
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
          '/settings/ai/indexes': ('Dữ liệu tìm kiếm', LucideIcons.database),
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
    final safetyNotice = currentPath.startsWith('/settings/ai/providers')
        ? const SizedBox.shrink()
        : KiteTooltip(
            message: 'Chỉ được kích hoạt khi có quyền đã xác thực, bằng chứng khớp đúng phiên bản và dữ liệu tìm kiếm đủ điều kiện. Thử nghiệm mô phỏng chưa chứng minh dịch vụ thật hoạt động hay nội dung AI có chất lượng.',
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
                    currentPath == '/settings/ai'
                        ? 'Cần xác minh đầy đủ trước khi kích hoạt. Thử nghiệm mô phỏng chưa xác nhận dịch vụ thật.'
                        : 'Cần xác minh đầy đủ trước khi kích hoạt. Kết quả thử nghiệm mô phỏng chưa chứng minh chất lượng AI hoặc khả năng hoạt động với dịch vụ thật.',
                    style: KiteText.of(context).muted.copyWith(fontSize: 12),
                  ),
                ),
              ],
            ),
          );
    if (currentPath == '/settings/ai') {
      return AdminScrollView(
        padding: const EdgeInsets.all(KiteSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            navigation,
            const SizedBox(height: KiteSpace.xl),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: KiteText.of(context).h3),
                  ),
                ),
                const SizedBox(width: KiteSpace.lg),
                Wrap(
                  spacing: KiteSpace.sm,
                  runSpacing: KiteSpace.sm,
                  children: actions,
                ),
              ],
            ),
            const SizedBox(height: KiteSpace.sm),
            Text(
              'Kết nối dịch vụ, xem cấu hình và kiểm tra điều kiện sử dụng AI.',
              style: KiteText.of(context).muted,
            ),
            const SizedBox(height: KiteSpace.xl),
            ...children,
            const SizedBox(height: KiteSpace.lg),
            safetyNotice,
          ],
        ),
      );
    }
    if (isForm) {
      return AdminEditorPage(
        icon: LucideIcons.slidersHorizontal,
        summary: 'Thiết lập dịch vụ AI bằng thông tin và quyền đã được người vận hành cấp.',
        notes: const [
          'Khóa truy cập chỉ gửi tới máy chủ và không hiển thị lại sau khi lưu.',
          'Nhấn Kiểm tra kết nối để kiểm tra địa chỉ và model đã chọn.',
        ],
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
          helpTitle: currentPath.startsWith('/settings/ai/providers')
              ? 'Hướng dẫn nhà cung cấp AI'
              : currentPath.startsWith('/settings/ai/configs')
              ? 'Hướng dẫn cấu hình vận hành'
              : 'Hướng dẫn dữ liệu tìm kiếm',
          helpSteps: currentPath.startsWith('/settings/ai/providers')
              ? const [
                  'Lọc danh sách, mở một phiên bản để xem cấu hình.',
                  'Thêm dịch vụ bằng thông tin đã được cấp; kiểm tra trước khi dùng.',
                ]
              : currentPath.startsWith('/settings/ai/configs')
              ? const [
                  'Mở cấu hình để xem dịch vụ AI và dữ liệu đang dùng.',
                  'Tạo bản nháp, kiểm tra tác động rồi kích hoạt khi đủ điều kiện.',
                ]
              : const [
                  'Mở bản ghi để xem nguồn tài liệu và trạng thái xử lý.',
                  'Xem trước khi tạo; duyệt chất lượng trước khi đưa vào cấu hình.',
                ],
          helpNotes: const [
            'Chỉ Admin được cấu hình. Kiểm tra hạn mức và quyền gọi trước khi chạy AI.',
            'Chưa có số liệu phí không có nghĩa là miễn phí. Thử mô phỏng chưa phải chạy thật.',
          ],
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
    this.loading = const AdminSkeleton.compact(label: 'Đang tải cấu hình…'),
  });
  final AsyncValue<T> value;
  final Widget Function(T) data;
  final VoidCallback retry;
  final Widget loading;

  @override
  Widget build(BuildContext context) => value.when(
    loading: () => loading,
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
