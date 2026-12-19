import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../assessment/presentation/assessment_screen.dart'
    show GoalContextCard;
import '../../career/career.dart';
import '../competency_providers.dart';
import '../domain/competency_profile.dart';

const _gap = SizedBox(height: AppSpacing.md);
const _gapLg = SizedBox(height: AppSpacing.lg);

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

    var profileFailed = false;
    List<Widget> body;
    if (sync.isLoading) {
      body = [const Center(child: CupertinoActivityIndicator())];
    } else if (sync.hasError) {
      body = [
        const Notice(
          'Chưa tải được mục tiêu hiện tại. Vui lòng thử lại.',
          tone: NoticeTone.error,
        ),
      ];
    } else if (goal == null) {
      body = [
        const Notice('Chọn mục tiêu nghề nghiệp để xem hồ sơ năng lực.'),
        _gapLg,
        ActionButton('Chọn mục tiêu', onPressed: () => context.push('/goal')),
      ];
    } else if (sourceGoal != null && sourceGoal != goal.id) {
      body = _unavailable(context, CompetencyAvailability.stale);
    } else {
      final profile = ref.watch(competencyProfileProvider);
      profileFailed = profile.hasError;
      body = [
        GoalContextCard(kicker: 'Mục tiêu nghề nghiệp', goal: goal),
        const SizedBox(height: AppSpacing.xl),
        ...profile.when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () => [const Center(child: CupertinoActivityIndicator())],
          error: (e, s) => [
            Notice(
              e is ApiFailure && (e.statusCode == 401 || e.statusCode == 403)
                  ? 'Phiên đăng nhập hoặc quyền truy cập không còn hợp lệ. Vui lòng đăng nhập lại.'
                  : 'Chưa tải được hồ sơ năng lực. Vui lòng thử lại.',
              tone: NoticeTone.error,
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
            final below = data.skills.where((s) => s.status == 'BELOW');
            return [
              const MutedText(
                'Kết quả đã công bố cho mục tiêu hiện tại. Điểm trên thang năng lực không phải phần trăm trả lời đúng.',
              ),
              const SectionTitle('Theo từng kỹ năng'),
              for (final skill in data.skills) ...[
                _SkillCard(skill: skill),
                _gapLg,
              ],
              if (below.isNotEmpty) ...[
                const SectionTitle('Kỹ năng cần củng cố'),
                MutedText(
                  'Cần củng cố: ${below.map((skill) => skill.name).join(', ')}.',
                ),
                _gap,
              ],
              if (data.skills.any((s) => s.status == 'INSUFFICIENT'))
                const Notice(
                  'Một số kỹ năng chưa đủ bằng chứng để kết luận đạt hay chưa đạt mục tiêu. Các kỹ năng đã đạt không thay thế bằng chứng còn thiếu.',
                  tone: NoticeTone.warning,
                )
              else if (data.skills.isNotEmpty &&
                  data.skills.every((s) => s.status == 'MET'))
                const Notice(
                  'Các kỹ năng trong kết quả này đã đạt mục tiêu công bố.',
                  tone: NoticeTone.success,
                )
              else if (data.skills.isEmpty)
                const Notice('Chưa có kết quả kỹ năng để kết luận.'),
              _gapLg,
              CupertinoExpansionTile(
                title: Text(
                  'Cách đọc kết quả',
                  style: AppTypography.bodyStrong(context),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const MutedText(
                      'Hồ sơ hiện cho biết kỹ năng cần củng cố, chưa có nhận định cụ thể về kiến thức bạn có thể hiểu sai.',
                    ),
                    const SectionTitle('Hiểu độ bất định'),
                    const MutedText(
                      'Điểm tròn là ước lượng, vạch đứng là mục tiêu. Đoạn ngang thể hiện ±1 SD, không phải khoảng tin cậy. Mỗi kỹ năng dùng trục logit riêng có nhãn giá trị; không so chiều dài giữa các trục.',
                    ),
                    const Notice(
                      'SD cho biết mức độ chưa chắc chắn của ước lượng. SD lớn hơn nghĩa là cần thận trọng hơn khi diễn giải; không phải điểm số hay mức độ hoàn thành.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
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
              const SizedBox(height: AppSpacing.sm),
              const MutedText(
                'Bạn sẽ xem bước học tiếp theo trước khi yêu cầu tạo lộ trình. Thao tác này chưa gọi AI.',
              ),
            ];
          },
        ),
      ];
    }
    return AppPage(
      title: 'Hồ sơ năng lực',
      compact: true,
      onRefresh: sync.isLoading
          ? null
          : () async {
              refresh();
            },
      back: true,
      children: [
        ...body,
        if (sync.hasError || profileFailed)
          const Hairline(space: AppSpacing.xl),
        if (sync.hasError || profileFailed)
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
    Notice(
      switch (state) {
        CompetencyAvailability.empty => 'Chưa có phiên đánh giá cho mục tiêu này. Hãy bắt đầu khi ngân hàng câu hỏi sẵn sàng.',
        CompetencyAvailability.insufficient => 'Chưa đủ bằng chứng khả dụng để công bố hồ sơ. Không suy ra đạt hoặc chưa đạt khi dữ liệu chưa đủ điều kiện.',
        _ => 'Kết quả này không còn phù hợp với mục tiêu hoặc phiên bản hiện tại. Tải lại hồ sơ để xem dữ liệu đủ điều kiện.',
      },
      tone: state == CompetencyAvailability.empty
          ? NoticeTone.info
          : NoticeTone.warning,
    ),
    _gapLg,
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
  Widget build(BuildContext context) {
    final (label, tone, icon) = switch (skill.status) {
      'MET' => (
        'Đạt mục tiêu',
        StatusTone.success,
        CupertinoIcons.checkmark_seal_fill,
      ),
      'BELOW' => (
        'Chưa đạt mục tiêu',
        StatusTone.warning,
        CupertinoIcons.chart_bar,
      ),
      _ => ('Chưa đủ bằng chứng', StatusTone.neutral, CupertinoIcons.question),
    };
    final figures = AppTypography.tabular(AppTypography.body(context));
    final hasEstimate = skill.status != 'INSUFFICIENT' && skill.theta != null;
    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.resolve(context, AppColors.tint),
                  borderRadius: BorderRadius.circular(AppRadius.input),
                ),
                child: Icon(
                  icon,
                  size: 18,
                  color: AppColors.resolve(context, AppColors.primary),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  skill.name,
                  style: AppTypography.cardTitle(context),
                ),
              ),
            ],
          ),
          _gap,
          Align(
            alignment: Alignment.centerLeft,
            child: StatusBadge(label, tone: tone),
          ),
          _gap,
          if (hasEstimate && skill.sd != null)
            _AbilityRange(
              theta: skill.theta!,
              sd: skill.sd!,
              target: skill.target,
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Mục tiêu đã công bố: ${skill.target.toStringAsFixed(2)}',
                style: AppTypography.tabular(AppTypography.caption(context)),
              ),
              const SizedBox(height: AppSpacing.xs),
              if (hasEstimate) ...[
                Text(
                  'Ước lượng hiện tại: ${skill.theta!.toStringAsFixed(2)}',
                  style: figures.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: AppSpacing.xs),
                if (skill.sd != null)
                  Text(
                    'Độ bất định (SD): ${skill.sd!.toStringAsFixed(2)}',
                    style: AppTypography.tabular(
                      AppTypography.caption(context),
                    ),
                  )
                else
                  const MutedText('Chưa có độ bất định để hiển thị.'),
              ] else
                const MutedText('Chưa công bố ước lượng năng lực.'),
              const Hairline(space: AppSpacing.sm),
              Text(
                '${skill.evidenceCount} lượt trả lời làm bằng chứng',
                style: AppTypography.tabular(AppTypography.caption(context)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A descriptive one-SD whisker on a labelled local logit axis, not a confidence
/// interval or a new ability estimate. Publication/scale eligibility is upstream.
class _AbilityRange extends StatelessWidget {
  const _AbilityRange({
    required this.theta,
    required this.sd,
    required this.target,
  });
  final double theta, sd, target;
  @override
  Widget build(BuildContext context) {
    final lower = theta - sd, upper = theta + sd;
    final lo = math.min(lower, target), hi = math.max(upper, target);
    final padding = hi == lo ? 1.0 : (hi - lo) * .2;
    final min = lo - padding, max = hi + padding;
    if (![lower, upper, min, max, max - min].every((v) => v.isFinite) ||
        sd < 0 ||
        max <= min) {
      return const SizedBox.shrink();
    }
    return Semantics(
      label:
          'Thang năng lực logit. Ước lượng ${theta.toStringAsFixed(2)}, độ bất định SD ${sd.toStringAsFixed(2)}, mục tiêu ${target.toStringAsFixed(2)}. Nét ngang là cộng trừ một SD, không phải khoảng tin cậy.',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 44,
              child: CustomPaint(
                key: const ValueKey('ability-uncertainty-plot'),
                painter: _AbilityPainter(
                  theta: theta,
                  lower: lower,
                  upper: upper,
                  target: target,
                  min: min,
                  max: max,
                  ink: AppColors.resolve(context, AppColors.ink),
                  accent: AppColors.resolve(context, AppColors.kickerInk),
                  track: AppColors.resolve(context, AppColors.line),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  min.toStringAsFixed(2),
                  style: AppTypography.tabular(AppTypography.caption(context)),
                ),
                Text(
                  max.toStringAsFixed(2),
                  style: AppTypography.tabular(AppTypography.caption(context)),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            const MutedText('Điểm: ước lượng · Vạch: mục tiêu · ±1 SD'),
            _gap,
          ],
        ),
      ),
    );
  }
}

class _AbilityPainter extends CustomPainter {
  const _AbilityPainter({
    required this.theta,
    required this.lower,
    required this.upper,
    required this.target,
    required this.min,
    required this.max,
    required this.ink,
    required this.accent,
    required this.track,
  });
  final double theta, lower, upper, target, min, max;
  final Color ink, accent, track;
  @override
  void paint(Canvas canvas, Size size) {
    double x(double v) => 8 + (v - min) / (max - min) * (size.width - 16);
    final y = size.height / 2;
    canvas.drawLine(
      Offset(8, y),
      Offset(size.width - 8, y),
      Paint()
        ..color = track
        ..strokeWidth = 2,
    );
    final range = Paint()
      ..color = ink.withValues(alpha: .5)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x(lower), y), Offset(x(upper), y), range);
    for (final v in [lower, upper]) {
      canvas.drawLine(
        Offset(x(v), y - 5),
        Offset(x(v), y + 5),
        Paint()
          ..color = ink
          ..strokeWidth = 2,
      );
    }
    canvas.drawLine(
      Offset(x(target), y - 15),
      Offset(x(target), y + 15),
      Paint()
        ..color = accent
        ..strokeWidth = 3,
    );
    canvas.drawCircle(Offset(x(theta), y), 6, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(covariant _AbilityPainter old) =>
      old.theta != theta ||
      old.lower != lower ||
      old.upper != upper ||
      old.target != target ||
      old.min != min ||
      old.max != max ||
      old.ink != ink ||
      old.accent != accent ||
      old.track != track;
}
