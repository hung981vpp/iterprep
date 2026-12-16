import 'package:cupertino_ui/cupertino_ui.dart';

import '../navigation/admin_section.dart';
import '../../core/theme/admin_theme.dart';
import 'admin_widgets.dart';

class SectionPlaceholder extends StatelessWidget {
  const SectionPlaceholder({super.key, required this.section});
  final AdminSection section;
  @override
  Widget build(BuildContext context) => AdminPage(
    title: section.title,
    subtitle: section.description,
    eyebrow: 'KHÔNG GIAN QUẢN TRỊ · ${section.group.toUpperCase()}',
    children: [
      Paper(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              CupertinoIcons.tray,
              size: 32,
              color: AdminColors.resolve(context, AdminColors.primary),
            ),
            const SizedBox(height: AdminSpacing.xl),
            Text(
              'Chưa triển khai chức năng',
              style: AdminTypography.cardTitle(context).copyWith(fontSize: 19),
            ),
            const SizedBox(height: AdminSpacing.md),
            Text(
              'Trang này đang được chuẩn bị. Bạn có thể quản lý công nghệ, kỹ năng và khung năng lực từ menu nội dung.',
              style: AdminTypography.caption(context)
                  .copyWith(fontSize: 15, height: 1.6),
            ),
          ],
        ),
      ),
    ],
  );
}
