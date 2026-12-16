import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../career/career.dart';
import '../domain/learning_plan.dart';
import '../domain/learning_repository.dart';
import '../learning_providers.dart';

String learningMessage(String? code) => switch (code) {
  'assessment_required' ||
  'assessment_evidence_unavailable' ||
  'new_assessment_required' =>
    'Cần kết quả đánh giá đủ điều kiện trước khi tạo lộ trình cá nhân hóa.',
  'ai_provider_unavailable' ||
  'managed_provider_unavailable' ||
  'ai_unavailable' ||
  'learning_unavailable' ||
  'ai_configuration_missing' ||
  'ai_configuration_invalid' ||
  'managed_configuration_invalid' ||
  'ai_v2_live_acceptance_required' ||
  'learning_policy_missing_or_invalid' =>
    'Dịch vụ AI chưa sẵn sàng. Bạn vẫn có thể xem các lộ trình còn hợp lệ.',
  'source_withdrawn' || 'current_knowledge_sources_required' => 'Nguồn kiến thức đã thay đổi hoặc chưa đủ điều kiện. Cần kiểm tra nguồn hiện tại.',
  'goal_not_current' || 'goal_not_found' || 'plan_scope_changed' =>
    'Mục tiêu đã thay đổi. Hãy cập nhật mục tiêu hiện tại.',
  'plan_policy_changed' ||
  'plan_evidence_changed' ||
  'assessment_evidence_changed' =>
    'Cấu hình hoặc bằng chứng đã thay đổi. Hãy tải lại trước khi tiếp tục.',
  'learning_reassessment_temporal_ineligible' ||
  'learning_reassessment_milestone_required' ||
  'reassessment_required' => 'Cần hoàn thành đúng nhiệm vụ đánh giá lại sau các bước học bắt buộc trước khi điều chỉnh lộ trình.',
  'idempotency_conflict' => 'Yêu cầu khôi phục không khớp. Hãy tải lại trạng thái; không tạo lại thao tác khi chưa xác minh.',
  'forbidden' || 'session_changed' =>
    'Phiên đăng nhập hoặc quyền truy cập đã thay đổi. Vui lòng đăng nhập lại.',
  'plan_adjustment_required' => 'Bạn đã có lộ trình đang học. Hãy xem lộ trình hiện tại trước khi tạo bản mới.',
  'quota_exceeded' || 'ai_quota_exceeded' =>
    'Đã chạm giới hạn sử dụng. Vui lòng thử lại khi được phép.',
  'ready' || 'replacement_ready' => 'Bằng chứng đủ điều kiện để gửi yêu cầu. Khả năng xử lý AI được server kiểm tra khi tiếp nhận.',
  _ => 'Chưa thể hoàn tất thao tác. Vui lòng tải lại trạng thái hoặc thử lại yêu cầu đang chờ.',
};

class LearningView {
  const LearningView({
    this.bundle,
    this.checkpoint = const LearningCheckpoint(),
    this.loading = false,
    this.busy = false,
    this.error,
    this.needsSync = false,
    this.more = false,
  });
  final LearningBundle? bundle;
  final LearningCheckpoint checkpoint;
  final bool loading, busy, needsSync, more;
  final String? error;
}

final learningControllerProvider =
    NotifierProvider.autoDispose<LearningController, LearningView>(
      LearningController.new,
    );

class LearningController extends Notifier<LearningView> {
  late LearningRepository _repo;
  CareerGoal? _goal;
  int _epoch = 0;
  @override
  LearningView build() {
    _repo = ref.watch(learningRepositoryProvider);
    _goal = ref.watch(goalProvider);
    final epoch = ++_epoch;
    if (_goal == null) return const LearningView();
    final repo = _repo, goal = _goal!;
    Future.microtask(() => _load(epoch, repo, goal));
    return const LearningView(loading: true);
  }

  bool _valid(int epoch) => ref.mounted && epoch == _epoch;
  String _message(Object error) => error is ApiFailure
      ? (error.statusCode == 401 || error.statusCode == 403
            ? learningMessage('forbidden')
            : learningMessage(error.code))
      : 'Chưa đọc hoặc lưu được trạng thái học tập. Vui lòng thử lại; chưa xác nhận thao tác mới.';
  Future<void> _load(
    int epoch,
    LearningRepository repo,
    CareerGoal goal, {
    String? error,
  }) async {
    try {
      if (goal.id == null) {
        throw const ApiFailure(
          'Chọn mục tiêu đã lưu.',
          code: 'goal_not_current',
        );
      }
      final cp = await repo.checkpoint(goal.id!);
      final bundle = await repo.load(goal, cp);
      if (_valid(epoch)) {
        state = LearningView(
          bundle: bundle,
          checkpoint: cp,
          error: error,
          more: bundle.history.length == 20,
        );
      }
    } catch (e) {
      if (_valid(epoch)) {
        state = LearningView(error: _message(e), needsSync: true);
      }
    }
  }

  Future<void> refresh() async {
    if (state.busy || state.loading || _goal == null) return;
    state = LearningView(loading: true, checkpoint: state.checkpoint);
    await _load(_epoch, _repo, _goal!);
  }

  static String _key() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final s = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }

  bool get _blocked =>
      state.loading ||
      state.busy ||
      state.needsSync ||
      state.checkpoint.pending != null ||
      _goal?.id == null;
  Future<void> generate({bool replacement = false}) async {
    if (_blocked ||
        state.bundle == null ||
        state.bundle!.job?.running == true ||
        state.bundle!.selected?.status == 'DRAFT' ||
        (state.bundle!.job?.hasDraft == true &&
            state.bundle!.selected?.runId != state.bundle!.job?.id)) {
      return;
    }
    final repo = _repo, goal = _goal!, epoch = _epoch, old = state;
    final expected = replacement ? old.bundle!.recovery : old.bundle!.readiness;
    final parent = old.bundle!.active;
    if (expected?.ready != true ||
        expected?.assessmentId == null ||
        (!replacement && parent != null) ||
        (replacement && (parent == null || parent.usable))) {
      return;
    }
    state = LearningView(
      bundle: old.bundle,
      checkpoint: old.checkpoint,
      busy: true,
    );
    try {
      final fresh = await repo.readiness(
        goal.id!,
        recoveryPlanId: replacement ? parent!.id : null,
      );
      if (!fresh.ready || fresh.assessmentId != expected!.assessmentId) {
        throw ApiFailure(
          'Evidence changed',
          code: fresh.ready ? 'assessment_evidence_changed' : fresh.code,
          statusCode: 409,
        );
      }
      if (!_valid(epoch)) return;
      final op = LearningMutation(
        replacement ? LearningCommand.replace : LearningCommand.generate,
        replacement ? parent!.id : goal.id!,
        _key(),
        assessmentId: fresh.assessmentId,
      );
      await _stage(epoch, repo, goal, old, op);
    } catch (e) {
      if (_valid(epoch)) {
        state = LearningView(
          bundle: old.bundle,
          checkpoint: old.checkpoint,
          error: _message(e),
          needsSync: true,
        );
      }
    }
  }

  Future<void> adjust() async {
    if (_blocked ||
        state.bundle == null ||
        state.bundle!.job?.running == true ||
        state.bundle!.selected?.status == 'DRAFT' ||
        (state.bundle!.job?.hasDraft == true &&
            state.bundle!.selected?.runId != state.bundle!.job?.id)) {
      return;
    }
    final old = state, repo = _repo, goal = _goal!, epoch = _epoch;
    final parent = old.bundle!.active,
        evidence = adjustmentEvidence(old.bundle!.active);
    if (parent == null || evidence == null) return;
    state = LearningView(
      bundle: old.bundle,
      checkpoint: old.checkpoint,
      busy: true,
    );
    try {
      final fresh = await repo.plan(parent.id);
      if (fresh.id != parent.id ||
          fresh.goalId != goal.id ||
          fresh.version != parent.version ||
          adjustmentEvidence(fresh) != evidence) {
        throw const ApiFailure(
          'Milestone changed',
          code: 'learning_reassessment_milestone_required',
          statusCode: 409,
        );
      }
      if (_valid(epoch)) {
        await _stage(
          epoch,
          repo,
          goal,
          old,
          LearningMutation(
            LearningCommand.adjust,
            parent.id,
            _key(),
            assessmentId: evidence,
          ),
        );
      }
    } catch (e) {
      if (_valid(epoch)) await _load(epoch, repo, goal, error: _message(e));
    }
  }

  Future<void> materialize() async {
    final job = state.bundle?.job;
    if (_blocked || job?.hasDraft != true) return;
    await _stage(
      _epoch,
      _repo,
      _goal!,
      state,
      LearningMutation(LearningCommand.materialize, job!.id, _key()),
    );
  }

  Future<void> transition(
    String id,
    int version,
    LearningCommand command,
  ) async {
    if (_blocked ||
        !{LearningCommand.confirm, LearningCommand.reject}.contains(command)) {
      return;
    }
    final old = state,
        repo = _repo,
        goal = _goal!,
        epoch = _epoch,
        selected = state.bundle?.selected;
    if (selected == null ||
        selected.id != id ||
        selected.version != version ||
        selected.status != 'DRAFT' ||
        (command == LearningCommand.confirm && !selected.usable)) {
      return;
    }
    state = LearningView(
      bundle: old.bundle,
      checkpoint: old.checkpoint,
      busy: true,
    );
    try {
      final fresh = await repo.plan(id);
      if (fresh.goalId != goal.id ||
          fresh.version != version ||
          fresh.status != 'DRAFT' ||
          (command == LearningCommand.confirm && !fresh.usable)) {
        throw const ApiFailure(
          'Plan changed',
          code: 'plan_evidence_changed',
          statusCode: 409,
        );
      }
      if (_valid(epoch)) {
        await _stage(
          epoch,
          repo,
          goal,
          old,
          LearningMutation(command, id, _key()),
        );
      }
    } catch (e) {
      if (_valid(epoch)) {
        state = LearningView(
          bundle: old.bundle,
          checkpoint: old.checkpoint,
          error: _message(e),
          needsSync: true,
        );
      }
    }
  }

  Future<void> _stage(
    int epoch,
    LearningRepository repo,
    CareerGoal goal,
    LearningView old,
    LearningMutation op,
  ) async {
    final cp = LearningCheckpoint(
      jobId: old.checkpoint.jobId,
      assessmentId: old.checkpoint.assessmentId,
      planId: old.checkpoint.planId,
      pending: op,
    );
    state = LearningView(bundle: old.bundle, checkpoint: cp, busy: true);
    try {
      if (!await repo.remember(goal.id!, old.checkpoint, cp)) {
        if (_valid(epoch)) await _load(epoch, repo, goal);
        return;
      }
    } catch (e) {
      if (_valid(epoch)) {
        state = LearningView(error: _message(e), needsSync: true);
      }
      return;
    }
    if (_valid(epoch)) await _execute(epoch, repo, goal, cp);
  }

  Future<void> retry() async {
    if (state.loading ||
        state.busy ||
        state.needsSync ||
        state.checkpoint.pending == null ||
        state.checkpoint.attempts >= 3 ||
        _goal == null) {
      return;
    }
    await _execute(_epoch, _repo, _goal!, state.checkpoint);
  }

  Future<void> _execute(
    int epoch,
    LearningRepository repo,
    CareerGoal goal,
    LearningCheckpoint cp,
  ) async {
    final op = cp.pending!;
    state = LearningView(bundle: state.bundle, checkpoint: cp, busy: true);
    try {
      await repo.dispatch(goal.id!, op);
      if (_valid(epoch)) await _load(epoch, repo, goal);
    } catch (e) {
      if (!_valid(epoch)) return;
      await _load(epoch, repo, goal, error: _message(e));
    }
  }

  Future<void> selectPlan(String id) async {
    if (_blocked) return;
    final cp = LearningCheckpoint(
      jobId: state.checkpoint.jobId,
      assessmentId: state.checkpoint.assessmentId,
      planId: id,
    );
    final epoch = _epoch,
        repo = _repo,
        goal = _goal!,
        expected = state.checkpoint;
    state = LearningView(loading: true, checkpoint: cp);
    try {
      await repo.remember(goal.id!, expected, cp);
      if (_valid(epoch)) await _load(epoch, repo, goal);
    } catch (e) {
      if (_valid(epoch)) {
        state = LearningView(error: _message(e), needsSync: true);
      }
    }
  }

  Future<void> moreHistory() async {
    if (_blocked || !state.more || state.bundle!.history.isEmpty) return;
    final old = state, epoch = _epoch, b = state.bundle!;
    state = LearningView(
      bundle: b,
      checkpoint: old.checkpoint,
      busy: true,
      more: true,
    );
    try {
      final rows = await _repo.history(_goal!.id!, cursor: b.history.last.id);
      if (!_valid(epoch)) return;
      if (rows.any((r) => b.history.any((old) => old.id == r.id))) {
        throw const FormatException('Repeated history page');
      }
      state = LearningView(
        bundle: LearningBundle(
          readiness: b.readiness,
          names: b.names,
          history: List.unmodifiable([...b.history, ...rows]),
          active: b.active,
          selected: b.selected,
          job: b.job,
          recovery: b.recovery,
        ),
        checkpoint: old.checkpoint,
        more: rows.length == 20,
      );
    } catch (e) {
      if (_valid(epoch)) {
        state = LearningView(
          bundle: b,
          checkpoint: old.checkpoint,
          error: _message(e),
          more: true,
        );
      }
    }
  }
}
