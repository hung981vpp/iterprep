import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../shared/widgets/widgets.dart';

class LearningScreen extends StatelessWidget {
  const LearningScreen({super.key});
  @override
  Widget build(BuildContext context) => const AppPage(
    title: 'Từng chút một,\nvững vàng hơn.',
    eyebrow: 'Không gian ôn tập',
    subtitle: 'Học có định hướng, theo nhịp của riêng bạn.',
    children: [
      Notice(
        'Chưa có lộ trình. Sau đánh giá, bạn sẽ được đề xuất bản nháp để xem và xác nhận.',
        icon: CupertinoIcons.map,
      ),
      SectionTitle('Góc thực hành'),
      PaperCard(
        child: MutedText(
          'Câu luyện tập, gợi ý, lời giải và nguồn tham khảo sẽ được nối ở bước phát triển Learning. Hiện chưa có bài luyện khả dụng.',
        ),
      ),
    ],
  );
}
