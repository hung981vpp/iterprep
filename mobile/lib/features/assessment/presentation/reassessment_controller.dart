import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../career/career.dart';
import '../../learning/presentation/learning_controller.dart'
    show learningMessage;
import '../data/api_assessment_repository.dart' show assessmentMessage;
import '../domain/reassessment.dart';
import '../reassessment_providers.dart';

String reassessmentMessage(String? code) => switch (code) {
  'assessment_identity_unavailable' || 'reassessment_identity_mismatch' => 'Chưa xác minh được loại đánh giá và bài gốc của phiên. Không tiếp tục từ thông tin chưa xác minh.',
  'comparison_scope_or_scale_mismatch' ||
  'comparison_target_version_mismatch' ||
  'comparison_requires_calibrated_evidence' ||
  'comparison_parameter_provenance_invalid' =>
    'Hai kết quả chưa đủ điều kiện so sánh trên cùng thang đo và mục tiêu.',
  'comparison_evidence_unavailable' ||
  'baseline_evidence_unavailable' ||
  'baseline_unavailable' =>
    'Bằng chứng chưa đủ hoặc không còn hiệu lực để so sánh.',
  'learning_reassessment_temporal_ineligible' ||
  'learning_reassessment_milestone_required' ||
  'task_prerequisite_incomplete' => 'Cần đánh giá lại sau khi hoàn thành các nhiệm vụ học bắt buộc. Kết quả lịch sử không tự hoàn thành nhiệm vụ này.',
  'goal_not_current' ||
  'plan_not_active' ||
  'plan_evidence_changed' ||
  'plan_policy_changed' => learningMessage(code),
  _ => assessmentMessage(code),
};

class ReassessmentView {
  const ReassessmentView({
    this.bundle,
    this.checkpoint = const ReassessmentCheckpoint(),
    this.loading = false,
    this.busy = false,
    this.needsSync = false,
    this.error,
  });
  final ReassessmentBundle? bundle;
  final ReassessmentCheckpoint checkpoint;
  final bool loading, busy, needsSync;
  final String? error;
}

final reassessmentControllerProvider = NotifierProvider.autoDispose
    .family<ReassessmentController, ReassessmentView, ReassessmentScope>(
      ReassessmentController.new,
    );

class ReassessmentController extends Notifier<ReassessmentView> {
  ReassessmentController(this.scope);
  final ReassessmentScope scope;
  late ReassessmentRepository _repo;
  CareerGoal? _goal;
  int _epoch = 0;
  @override
  ReassessmentView build() {
    _repo = ref.watch(reassessmentRepositoryProvider);
    _goal = ref.watch(goalProvider);
    final epoch = ++_epoch, repo = _repo, goal = _goal;
    if (goal == null || goal.id != scope.goalId) {
      return ReassessmentView(
        error: reassessmentMessage('goal_not_current'),
        needsSync: true,
      );
    }
    Future.microtask(() => _load(epoch, repo, goal));
    return const ReassessmentView(loading: true);
  }

  bool _valid(int e) => ref.mounted && e == _epoch;
  String _error(Object e) => e is ApiFailure
      ? (e.statusCode == 401 || e.statusCode == 403
            ? learningMessage('forbidden')
            : reassessmentMessage(e.code))
      : 'Chưa xác minh được trạng thái đánh giá lại. Vui lòng tải lại trước khi tiếp tục.';
  Future<void> _load(
    int epoch,
    ReassessmentRepository repo,
    CareerGoal goal, {
    String? error,
  }) async {
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final cp = await repo.checkpoint(scope),
            b = await repo.load(goal, scope, cp);
        if (!cp.sameAs(await repo.checkpoint(scope))) continue;
        if (_valid(epoch)) {
          state = ReassessmentView(bundle: b, checkpoint: cp, error: error);
        }
        return;
      }
      throw StateError('Journal changed during read');
    } catch (e) {
      if (_valid(epoch)) {
        state = ReassessmentView(error: _error(e), needsSync: true);
      }
    }
  }

  Future<void> refresh() async {
    if (state.loading || state.busy || _goal == null) return;
    state = ReassessmentView(loading: true, checkpoint: state.checkpoint);
    await _load(_epoch, _repo, _goal!);
  }

  bool get _blocked =>
      state.loading ||
      state.busy ||
      state.needsSync ||
      state.checkpoint.pending != null ||
      _goal?.id != scope.goalId;
  static String _key() {
    final r = Random.secure(), b = List.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final s = b.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }

  bool allowed(
    ReassessmentBundle b,
    ReassessmentAction action, {
    String? option,
  }) {
    final s = b.record?.session;
    if (b.foreignSession) return false;
    return switch (action) {
      ReassessmentAction.start =>
        b.taskUsable && b.ready && (s == null || s.terminal),
      ReassessmentAction.answer =>
        b.taskUsable &&
            s?.status == 'ACTIVE' &&
            s?.question?.options.any((o) => o.id == option) == true,
      ReassessmentAction.pause => s?.status == 'ACTIVE',
      ReassessmentAction.resume => b.taskUsable && s?.status == 'PAUSED',
      ReassessmentAction.cancel => s != null && !s.terminal,
      ReassessmentAction.next || ReassessmentAction.finish =>
        b.taskUsable && s?.status == 'ACTIVE' && s?.question == null,
      ReassessmentAction.complete =>
        b.taskUsable &&
            s?.status == 'COMPLETED' &&
            s?.resultAvailable == true &&
            b.record?.comparison != null,
    };
  }

  Future<void> act(ReassessmentAction action, {String? option}) async {
    final old = state;
    if (_blocked ||
        old.bundle == null ||
        !allowed(old.bundle!, action, option: option)) {
      return;
    }
    final epoch = _epoch, repo = _repo, goal = _goal!;
    state = ReassessmentView(
      bundle: old.bundle,
      checkpoint: old.checkpoint,
      busy: true,
    );
    try {
      final fresh = await repo.load(goal, scope, old.checkpoint);
      if (!_valid(epoch)) return;
      if (!allowed(fresh, action, option: option) ||
          fresh.record?.session.id != old.bundle!.record?.session.id ||
          fresh.record?.session.question?.itemId !=
              old.bundle!.record?.session.question?.itemId) {
        state = ReassessmentView(
          bundle: fresh,
          checkpoint: old.checkpoint,
          error:
              'Phiên hoặc điều kiện đã thay đổi. Hãy kiểm tra trạng thái mới.',
        );
        return;
      }
      final session = fresh.record?.session;
      final op = ReassessmentMutation(
        action,
        action == ReassessmentAction.start
            ? scope.goalId
            : action == ReassessmentAction.complete
            ? scope.taskId
            : session!.id,
        _key(),
        itemId: action == ReassessmentAction.answer
            ? session!.question!.itemId
            : null,
        optionId: action == ReassessmentAction.answer ? option : null,
        assessmentId: action == ReassessmentAction.complete
            ? session!.id
            : null,
      );
      if (!await repo.remember(
        scope,
        old.checkpoint,
        ReassessmentCheckpoint(
          sessionId: session?.id ?? old.checkpoint.sessionId,
          pending: op,
        ),
      )) {
        if (_valid(epoch)) await _load(epoch, repo, goal);
        return;
      }
      if (_valid(epoch)) await _execute(epoch, repo, goal, op);
    } catch (e) {
      if (_valid(epoch)) await _load(epoch, repo, goal, error: _error(e));
    }
  }

  Future<void> _execute(
    int epoch,
    ReassessmentRepository repo,
    CareerGoal goal,
    ReassessmentMutation op,
  ) async {
    try {
      await repo.dispatch(scope, op);
      if (_valid(epoch)) await _load(epoch, repo, goal);
    } catch (e) {
      if (_valid(epoch)) await _load(epoch, repo, goal, error: _error(e));
    }
  }

  Future<void> retry() async {
    final cp = state.checkpoint;
    if (state.busy ||
        state.loading ||
        state.needsSync ||
        cp.pending == null ||
        cp.attempts >= 3 ||
        _goal?.id != scope.goalId) {
      return;
    }
    state = ReassessmentView(bundle: state.bundle, checkpoint: cp, busy: true);
    await _execute(_epoch, _repo, _goal!, cp.pending!);
  }

  Future<void> select(String id) async {
    if (_blocked ||
        state.bundle == null ||
        !state.bundle!.history.any(
          (r) =>
              r.id == id &&
              r.mode == 'REASSESS' &&
              r.baselineId == scope.baselineId,
        )) {
      return;
    }
    final old = state, epoch = _epoch, repo = _repo, goal = _goal!;
    state = ReassessmentView(loading: true, checkpoint: old.checkpoint);
    try {
      await repo.remember(
        scope,
        old.checkpoint,
        ReassessmentCheckpoint(sessionId: id),
      );
      if (_valid(epoch)) await _load(epoch, repo, goal);
    } catch (e) {
      if (_valid(epoch)) {
        state = ReassessmentView(error: _error(e), needsSync: true);
      }
    }
  }
}
