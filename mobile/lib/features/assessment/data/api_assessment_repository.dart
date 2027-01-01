import '../../../core/network/api_client.dart';
import '../../career/domain/career_goal.dart';
import '../domain/assessment_readiness.dart';
import '../domain/assessment_repository.dart';
import '../domain/assessment_session.dart';
import '../domain/reassessment.dart';
import 'session_ownership.dart';

String assessmentMessage(String? code) => switch (code) {
  'ready' => 'Bạn đã có thể bắt đầu đánh giá.',
  'exploratory_ready' => 'Bài thăm dò gồm các câu hỏi được phân bổ theo 6 kỹ năng. Chưa áp dụng GACAT thích ứng hoặc hiệu chuẩn IRT; kết quả chỉ ghi nhận số câu đúng, không kết luận năng lực.',
  'exploratory_release_unavailable' =>
    'Đợt đánh giá thăm dò chưa được mở hoặc đã dừng.',
  'exploratory_baseline_not_supported' =>
    'Kết quả thăm dò chưa dùng làm mốc so sánh năng lực.',
  'assessment_already_open' =>
    'Bạn có phiên đang mở. Hãy tiếp tục phiên hiện tại.',
  'candidate_pool_insufficient' || 'candidate_coverage_insufficient' =>
    'Chưa đủ câu hỏi độc lập đã được duyệt cho mục tiêu này.',
  'item_expired' ||
  'assessment_expired' => 'Thời hạn đã hết. Tải lại để xem trạng thái phiên.',
  'item_withdrawn' => 'Câu hỏi đã được rút. Tải lại để nhận trạng thái mới.',
  'framework_not_published' ||
  'framework_unavailable' => 'Khung năng lực chưa sẵn sàng cho đánh giá.',
  'item_not_current' ||
  'assessment_not_active' ||
  'assessment_not_paused' ||
  'assessment_terminal' => 'Phiên đã thay đổi. Tải lại trước khi tiếp tục.',
  'session_changed' => 'Phiên đăng nhập đã thay đổi. Vui lòng đăng nhập lại.',
  _ => 'Chưa thể thực hiện đánh giá. Vui lòng thử lại sau.',
};

class ApiAssessmentRepository implements AssessmentRepository {
  ApiAssessmentRepository(this.api, {this.owners});
  final SessionOwnership? owners;
  final ApiClient api;
  @override
  Future<AssessmentHistoryEntry> identity(AssessmentSession session) =>
      sessionIdentity(api, session);
  Future<void> _initial(String id) async {
    final s = await get(id);
    if (s.id != id) throw const FormatException('Session ID mismatch');
    final i = await identity(s);
    if (i.mode != 'INITIAL') {
      throw const ApiFailure(
        'Use scoped reassessment',
        code: 'reassessment_route_required',
        statusCode: 409,
      );
    }
  }

  Future<dynamic> _request(
    String path, {
    String method = 'GET',
    Object? body,
    String? key,
  }) async {
    try {
      return await api.request(
        path,
        method: method,
        data: body,
        idempotencyKey: key,
      );
    } on ApiFailure catch (e) {
      throw ApiFailure(
        e.code == null ? e.message : assessmentMessage(e.code),
        code: e.code,
        statusCode: e.statusCode,
      );
    }
  }

  @override
  Future<AssessmentReadiness> readiness(CareerGoal goal) async {
    if (goal.id == null) {
      return const AssessmentReadiness(
        ready: false,
        reason: 'Hãy lưu mục tiêu trước khi đánh giá.',
      );
    }
    final json = Map<String, dynamic>.from(
      await _request('goals/${goal.id}/assessment-readiness') as Map,
    );
    return AssessmentReadiness(
      ready: json['ready'] as bool,
      reason: assessmentMessage(json['code'] as String),
      code: json['code'] as String,
    );
  }

  @override
  Future<Map<String, String>> skillNames(String frameworkId) async {
    final json = await _request('catalog/frameworks/$frameworkId') as Map;
    return {
      for (final skill in json['skills'] as List)
        skill['id'] as String: skill['name'] as String,
    };
  }

  @override
  Future<AssessmentSession?> current() async {
    final pending = await owners?.pendingSession();
    if (pending != null) return get(pending);
    final json = await _request('assessments/current');
    return json == null ? null : parse(json);
  }

  @override
  Future<AssessmentSession> get(String id) async =>
      parse(await _request('assessments/$id'));
  @override
  Future<AssessmentSession> start(String goalId, String key) async => parse(
    await _request(
      'assessments',
      method: 'POST',
      body: {'goal_id': goalId, 'mode': 'INITIAL'},
      key: key,
    ),
  );
  @override
  Future<AssessmentSession> answer(
    String id,
    String itemId,
    String optionId,
    String key,
  ) async {
    await _initial(id);
    return parse(
      await _request(
        'assessments/$id/answers',
        method: 'POST',
        body: {'item_id': itemId, 'option_id': optionId},
        key: key,
      ),
    );
  }

  @override
  Future<AssessmentSession> transition(
    String id,
    String action,
    String key,
  ) async {
    if (!{'pause', 'resume', 'cancel', 'next', 'finish'}.contains(action)) {
      throw ArgumentError('Unknown assessment action');
    }
    await _initial(id);
    return parse(
      await _request('assessments/$id/$action', method: 'POST', key: key),
    );
  }

  static AssessmentSession parse(dynamic raw) {
    final j = Map<String, dynamic>.from(raw as Map);
    final status = j['status'] as String;
    if (!{'ACTIVE', 'PAUSED', 'COMPLETED', 'CANCELLED'}.contains(status)) {
      throw const FormatException('Session status');
    }
    final mode = j['measurement_mode'] as String;
    if (!{'CALIBRATED', 'EXPLORATORY'}.contains(mode)) {
      throw const FormatException('Measurement mode');
    }
    final count = j['answered_count'] as int;
    if (count < 0) throw const FormatException('Evidence count');
    final q = j['current_item'] as Map?;
    final options = q == null
        ? <AssessmentChoice>[]
        : (q['options'] as List)
              .map(
                (o) => AssessmentChoice(o['id'] as String, o['text'] as String),
              )
              .toList();
    if (q != null &&
        (options.length < 2 ||
            options.map((o) => o.id).toSet().length != options.length)) {
      throw const FormatException('Choice identity');
    }
    final available = j['result_available'] as bool;
    return AssessmentSession(
      id: j['id'] as String,
      goalId: j['goal_id'] as String,
      status: status,
      answeredCount: count,
      measurementMode: mode,
      resultAvailable: available,
      expiresAt: DateTime.parse(j['expires_at'] as String),
      stopReason: j['stop_reason'] as String?,
      exploratorySummary: mode == 'EXPLORATORY' && status == 'COMPLETED'
          ? List.unmodifiable(
              (j['exploratory_summary'] as List? ?? []).map((r) {
                final answered = r['answered'] as int;
                final correct = r['correct'] as int;
                if (answered < 0 || correct < 0 || correct > answered) {
                  throw const FormatException('Exploratory observation count');
                }
                return ExploratoryObservation(
                  r['skill_id'] as String,
                  answered,
                  correct,
                );
              }),
            )
          : const [],
      question: q == null
          ? null
          : AssessmentQuestion(
              itemId: q['item_id'] as String,
              number: q['number'] as int,
              stem: q['stem'] as String,
              codeSnippet: q['code_snippet'] as String?,
              options: List.unmodifiable(options),
              expiresAt: DateTime.parse(q['expires_at'] as String),
            ),
      results: List.unmodifiable(
        available && status == 'COMPLETED' && mode == 'CALIBRATED'
            ? (j['results'] as List).map((r) {
                final s = r['status'] as String;
                if (!{'MET', 'BELOW', 'INSUFFICIENT'}.contains(s)) {
                  throw const FormatException('Result status');
                }
                double? number(dynamic v) {
                  if (v == null) return null;
                  final n = (v as num).toDouble();
                  if (!n.isFinite) {
                    throw const FormatException('Nonfinite result');
                  }
                  return n;
                }

                return AssessmentSkillResult(
                  r['skill_id'] as String,
                  r['evidence_count'] as int,
                  s,
                  s == 'INSUFFICIENT' ? null : number(r['theta_hat']),
                  s == 'INSUFFICIENT' ? null : number(r['posterior_sd']),
                );
              })
            : <AssessmentSkillResult>[],
      ),
    );
  }
}
