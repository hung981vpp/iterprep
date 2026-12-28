import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';

class ProfileHelpScreen extends StatefulWidget {
  const ProfileHelpScreen({super.key});

  @override
  State<ProfileHelpScreen> createState() => _ProfileHelpScreenState();
}

class _ProfileHelpScreenState extends State<ProfileHelpScreen> {
  final _search = TextEditingController();
  String _query = '';

  static const _questions = [
    (
      title: 'Bắt đầu đánh giá như thế nào?',
      answer:
          'Chọn mục tiêu nghề nghiệp ở Trang chủ, sau đó mở Đánh giá '
          'để xem điều kiện và bắt đầu đợt đang được mở cho mục tiêu của bạn.',
      route: '/assessment',
      action: 'Mở đánh giá',
    ),
    (
      title: 'Đánh giá thăm dò có ý nghĩa gì?',
      answer:
          'Thăm dò giúp bạn làm quen với câu hỏi và xem số câu đúng, đã làm '
          'theo kỹ năng. Đây chưa phải kết quả năng lực chính thức và không '
          'đồng nghĩa với việc bạn đã đạt yêu cầu của vị trí.',
      route: null,
      action: null,
    ),
    (
      title: 'Đọc hồ sơ năng lực như thế nào?',
      answer:
          'Hồ sơ hiển thị kết quả được công bố cho mục tiêu hiện tại khi '
          'đủ điều kiện. Điểm năng lực là ước lượng, không phải phần trăm trả '
          'lời đúng. Độ bất định càng lớn thì càng cần thận trọng khi đọc kết quả.',
      route: '/competency',
      action: 'Xem hồ sơ năng lực',
    ),
    (
      title: 'Tìm lại kết quả đánh giá ở đâu?',
      answer:
          'Mở Lịch sử đánh giá trong màn Cá nhân để xem các phiên đánh giá '
          'đã lưu cho mục tiêu hiện tại. Kết quả cũ không tự thay thế hồ sơ '
          'năng lực mới nhất.',
      route: '/history',
      action: 'Mở lịch sử đánh giá',
    ),
    (
      title: 'Làm sao đổi tên hiển thị?',
      answer:
          'Mở Thông tin cá nhân, nhập tên mới rồi chọn Lưu tên. '
          'Tên chỉ được cập nhật sau khi ứng dụng xác nhận lưu thành công.',
      route: '/profile/account',
      action: 'Mở thông tin cá nhân',
    ),
    (
      title: 'Khi mất kết nối thì nên làm gì?',
      answer:
          'Kiểm tra mạng rồi dùng Thử lại trên màn hình đang mở. '
          'Nếu ứng dụng báo yêu cầu đang chờ xác minh, hãy kiểm tra trạng thái '
          'yêu cầu đó trước khi gửi lại. Đăng nhập lại nếu phiên đã hết hạn.',
      route: null,
      action: null,
    ),
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matches = _questions.where(
      (q) => '${q.title} ${q.answer}'.toLowerCase().contains(_query),
    );
    return AppPage(
      title: 'Trung tâm trợ giúp',
      compact: true,
      back: true,
      children: [
        Text('Bạn cần giúp gì?', style: AppTypography.section(context)),
        const SizedBox(height: AppSpacing.md),
        CupertinoSearchTextField(
          controller: _search,
          placeholder: 'Tìm hướng dẫn…',
          style: AppTypography.body(context),
          onChanged: (value) =>
              setState(() => _query = value.trim().toLowerCase()),
        ),
        const SizedBox(height: AppSpacing.xl),
        if (matches.isEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          ExcludeSemantics(
            child: Icon(
              CupertinoIcons.search_circle,
              size: 44,
              color: AppColors.resolve(context, AppColors.muted),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Chưa tìm thấy hướng dẫn phù hợp.',
            textAlign: TextAlign.center,
            style: AppTypography.body(context),
          ),
          CupertinoButton(
            onPressed: () {
              _search.clear();
              setState(() => _query = '');
            },
            child: const Text('Xóa tìm kiếm'),
          ),
        ],
        for (final question in matches) ...[
          PaperCard(
            padding: AppSpacing.xs,
            child: CupertinoExpansionTile(
              key: ValueKey(question.title),
              title: Text(
                question.title,
                style: AppTypography.bodyStrong(context),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(question.answer, style: AppTypography.body(context)),
                    if (question.route != null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      ActionButton(
                        question.action!,
                        onPressed: () => context.push(question.route!),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}
