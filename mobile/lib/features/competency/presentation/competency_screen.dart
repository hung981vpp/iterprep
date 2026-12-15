import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../competency_providers.dart';
import '../domain/competency_profile.dart';

class CompetencyScreen extends ConsumerWidget {
  const CompetencyScreen({super.key, this.sourceGoal, this.sourceAssessment});
  final String? sourceGoal, sourceAssessment;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(goalRefreshProvider);
    final goal = ref.watch(goalProvider);
    void refresh() {
      ref.invalidate(competencyProfileProvider);
      ref.invalidate(goalRefreshProvider);
    }

    List<Widget> body;
    if (sync.isLoading) {
      body = [const Center(child: CupertinoActivityIndicator())];
    } else if (sync.hasError) {
      body = [
        const Notice('Chưa tải được mục tiêu hiện tại. Vui lòng thử lại.'),
      ];
    } else if (goal == null) {
      body = [
        const Notice('Chọn mục tiêu nghề nghiệp để xem hồ sơ năng lực.'),
        const SizedBox(height: 16),
        ActionButton('Chọn mục tiêu', onPressed: () => context.push('/goal')),
      ];
    } else if (sourceGoal != null && sourceGoal != goal.id) {
      body = _unavailable(context, CompetencyAvailability.stale);
    } else {
      final profile = ref.watch(competencyProfileProvider);
      body = [
        PaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                goal.role,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              MutedText('${goal.level} · ${goal.technology}'),
            ],
          ),
        ),
        const SizedBox(height: 20),
        ...profile.when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () => [const Center(child: CupertinoActivityIndicator())],
          error: (e, s) => [
            Notice(
              e is ApiFailure && (e.statusCode == 401 || e.statusCode == 403)
                  ? 'Phiên đăng nhập hoặc quyền truy cập không còn hợp lệ. Vui lòng đăng nhập lại.'
                  : 'Chưa tải được hồ sơ năng lực. Vui lòng thử lại.',
            ),
          ],
          data: (data) {
            if (data == null) {
              return [const Notice('Chưa có hồ sơ cho mục tiêu này.')];
            }
            if (sourceAssessment != null &&
                data.assessmentId != null &&
                sourceAssessment != data.assessmentId) {
              return _unavailable(context, CompetencyAvailability.stale);
            }
            if (data.availability != CompetencyAvailability.published) {
              return _unavailable(context, data.availability);
            }
            return [
              const Notice(
                'Kết quả đã công bố cho mục tiêu hiện tại. Điểm trên thang năng lực không phải phần trăm trả lời đúng.',
              ),
              const SizedBox(height: 20),
              const SectionTitle('Theo từng kỹ năng'),
              for (final skill in data.skills) ...[
                _SkillCard(skill: skill),
                const SizedBox(height: 14),
              ],
              const SectionTitle('Kỹ năng cần củng cố'),
              if (data.skills.any((s) => s.status == 'BELOW')) ...[
                for (final skill in data.skills.where(
                  (s) => s.status == 'BELOW',
                )) ...[
                  PaperCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          skill.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        const MutedText(
                          'Kết quả công bố: chưa đạt mục tiêu của kỹ năng này.',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
              if (data.skills.any((s) => s.status == 'INSUFFICIENT'))
                const Notice(
                  'Một số kỹ năng chưa đủ bằng chứng để kết luận đạt hay chưa đạt mục tiêu. Các kỹ năng đã đạt không thay thế bằng chứng còn thiếu.',
                )
              else if (data.skills.isNotEmpty &&
                  data.skills.every((s) => s.status == 'MET'))
                const Notice(
                  'Các kỹ năng trong kết quả này đã đạt mục tiêu công bố.',
                )
              else if (data.skills.isEmpty)
                const Notice('Chưa có kết quả kỹ năng để kết luận.'),
              const SizedBox(height: 14),
              const MutedText(
                'Hồ sơ hiện cho biết kỹ năng cần củng cố, chưa có nhận định cụ thể về kiến thức bạn có thể hiểu sai.',
              ),
              const SectionTitle('Hiểu độ bất định'),
              const Notice(
                'SD cho biết mức độ chưa chắc chắn của ước lượng. SD lớn hơn nghĩa là cần thận trọng hơn khi diễn giải; không phải điểm số hay mức độ hoàn thành.',
              ),
              const SizedBox(height: 20),
              ActionButton(
                'Đến không gian học',
                onPressed: () => context.push(
                  Uri(
                    path: '/learning',
                    queryParameters: {
                      'goal': goal.id!,
                      'assessment': data.assessmentId!,
                    },
                  ).toString(),
                ),
              ),
              const SizedBox(height: 10),
              const MutedText(
                'Bạn sẽ xem bước học tiếp theo trước khi yêu cầu tạo lộ trình. Thao tác này chưa gọi AI.',
              ),
            ];
          },
        ),
      ];
    }
    return AppPage(
      title: 'Hiểu rõ\nnăng lực của bạn.',
      eyebrow: 'Hồ sơ năng lực',
      back: true,
      subtitle: 'Nhìn vào bằng chứng để biết mình cần củng cố điều gì.',
      children: [
        ...body,
        const SizedBox(height: 20),
        ActionButton(
          'Tải lại hồ sơ',
          secondary: true,
          onPressed: sync.isLoading ? null : refresh,
        ),
      ],
    );
  }

  List<Widget> _unavailable(
    BuildContext context,
    CompetencyAvailability state,
  ) => [
    Notice(switch (state) {
      CompetencyAvailability.empty => 'Chưa có phiên đánh giá cho mục tiêu này. Hãy bắt đầu khi ngân hàng câu hỏi sẵn sàng.',
      CompetencyAvailability.insufficient => 'Chưa đủ bằng chứng khả dụng để công bố hồ sơ. Không suy ra đạt hoặc chưa đạt khi dữ liệu chưa đủ điều kiện.',
      _ => 'Kết quả này không còn phù hợp với mục tiêu hoặc phiên bản hiện tại. Tải lại hồ sơ để xem dữ liệu đủ điều kiện.',
    }),
    const SizedBox(height: 16),
    if (state == CompetencyAvailability.stale)
      ActionButton(
        'Xem hồ sơ mục tiêu hiện tại',
        onPressed: () => context.go('/competency'),
      )
    else
      ActionButton(
        'Xem điều kiện đánh giá',
        onPressed: () => context.go('/assessment'),
      ),
  ];
}

class _SkillCard extends StatelessWidget {
  const _SkillCard({required this.skill});
  final CompetencySkill skill;
  @override
  Widget build(BuildContext context) => PaperCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              skill.status == 'MET'
                  ? CupertinoIcons.checkmark_seal_fill
                  : CupertinoIcons.chart_bar,
              size: 22,
              color: AppColors.resolve(context, AppColors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                skill.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(switch (skill.status) {
          'MET' => 'Đạt mục tiêu',
          'BELOW' => 'Chưa đạt mục tiêu',
          _ => 'Chưa đủ bằng chứng',
        }, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        MutedText('Mục tiêu đã công bố: ${skill.target.toStringAsFixed(2)}'),
        if (skill.status != 'INSUFFICIENT' && skill.theta != null) ...[
          const SizedBox(height: 6),
          Text('Ước lượng hiện tại: ${skill.theta!.toStringAsFixed(2)}'),
          if (skill.sd != null) ...[
            const SizedBox(height: 6),
            MutedText('Độ bất định (SD): ${skill.sd!.toStringAsFixed(2)}'),
          ] else
            const MutedText('Chưa có độ bất định để hiển thị.'),
        ] else
          const MutedText('Chưa công bố ước lượng năng lực.'),
        const SizedBox(height: 8),
        MutedText('${skill.evidenceCount} lượt trả lời làm bằng chứng'),
      ],
    ),
  );
}
