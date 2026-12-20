import 'package:material_ui/material_ui.dart';
import 'package:kite_ui/shadcn.dart';

import '../../core/theme/admin_theme.dart';
import '../navigation/admin_section.dart';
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
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AdminColors.resolve(context, AdminColors.tint),
                borderRadius: BorderRadius.circular(AdminRadius.input),
              ),
              child: Icon(
                LucideIcons.inbox,
                size: 22,
                color: AdminColors.resolve(context, AdminColors.primary),
              ),
            ),
            const SizedBox(height: AdminSpacing.lg),
            Text(
              'Chưa triển khai chức năng',
              style: AdminTypography.cardTitle(context),
            ),
            const SizedBox(height: AdminSpacing.sm),
            Text(
              'Trang này đang được chuẩn bị. Bạn có thể quản lý công nghệ, kỹ năng và khung năng lực từ menu nội dung.',
              style: AdminTypography.caption(context)
                  .copyWith(fontSize: 14.5, height: 1.55),
            ),
          ],
        ),
      ),
    ],
  );
}
