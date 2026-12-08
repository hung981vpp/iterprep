import 'package:cupertino_ui/cupertino_ui.dart';

import '../navigation/admin_section.dart';
import '../../core/theme/admin_theme.dart';

class SectionPlaceholder extends StatelessWidget {
  const SectionPlaceholder({super.key, required this.section});
  final AdminSection section;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 24 : 48),
    child: Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'KHÔNG GIAN QUẢN TRỊ · ${section.group.toUpperCase()}',
              style: const TextStyle(
                fontSize: 11,
                letterSpacing: 1.5,
                color: AdminColors.primary,
              ),
            ),
            const SizedBox(height: 20),
            Semantics(
              header: true,
              child: Text(
                section.title,
                style: const TextStyle(
                  fontFamily: 'Lora',
                  fontSize: 36,
                  height: 1.3,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              section.description,
              style: const TextStyle(color: AdminColors.muted),
            ),
            const SizedBox(height: 36),
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: AdminColors.paper,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AdminColors.line),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    CupertinoIcons.tray,
                    size: 32,
                    color: AdminColors.primary,
                  ),
                  SizedBox(height: 20),
                  Text(
                    'Chưa kết nối dữ liệu',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Đây là khung điều hướng để phát triển tiếp. Xác thực, phân quyền và nghiệp vụ quản trị chưa được triển khai.',
                    style: TextStyle(color: AdminColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
