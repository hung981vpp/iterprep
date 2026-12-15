import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../career/career.dart';
import '../../learning/presentation/learning_controller.dart'
    show learningMessage;
import '../domain/practice.dart';
import '../domain/practice_repository.dart';
import '../practice_providers.dart';

String practiceMessage(String? code) => switch (code) {
  'ready' => 'Có thể yêu cầu một câu đủ điều kiện trong ngân hàng.',
  'practice_bank_unavailable_or_pending_review' =>
    'Chưa có câu luyện tập đủ điều kiện hoặc câu mới còn chờ kiểm duyệt.',
  'task_prerequisite_incomplete' =>
    'Hãy hoàn thành các nhiệm vụ trước theo lộ trình.',
  'task_already_completed' =>
    'Nhiệm vụ đã hoàn thành. Bạn vẫn có thể xem lịch sử.',
  'plan_not_active' || 'plan_evidence_changed' || 'plan_policy_changed' => 'Lộ trình đã thay đổi hoặc không còn sử dụng được. Quay lại kiểm tra lộ trình.',
  'practice_item_expired' => 'Câu luyện tập đã hết hạn. Không tự phát hành câu thay thế; hãy kiểm tra trạng thái.',
  'practice_item_not_issued' => 'Câu này không còn ở trạng thái chờ trả lời. Hãy tải lại để xem kết quả hiện tại.',
  'practice_evidence_withdrawn' ||
  'source_withdrawn' ||
  'question_no_longer_eligible' => 'Nội dung hoặc nguồn đã thay đổi. Câu này chưa đủ điều kiện để tiếp tục luyện tập.',
  'practice_hint_limit' => 'Đã dùng hết số gợi ý được phép cho câu này.',
  'grounded_hint_unavailable' =>
    'Chưa có trích đoạn nguồn đủ điều kiện để làm gợi ý.',
  'practice_criteria_not_met' => 'Chưa đáp ứng tiêu chí hoàn thành do server kiểm tra. Tiếp tục luyện tập khi sẵn sàng.',
  'invalid_option' => 'Phương án này không còn phù hợp với câu đang mở.',
  'generation_pending_or_failed' =>
    'Chưa có câu AI được phát hành từ yêu cầu này.',
  'review_release_or_eligibility_required' =>
    'Câu AI cần được kiểm duyệt và phát hành trước khi dùng luyện tập.',
  'practice_task_required' => 'Nhiệm vụ này không phải bài luyện tập.',
  _ => learningMessage(code),
};

class PracticeView {
  const PracticeView({
    this.bundle,
    this.checkpoint = const PracticeCheckpoint(),
    this.loading = false,
    this.busy = false,
    this.error,
    this.needsSync = false,
    this.more = false,
    this.hint,
  });
  final PracticeBundle? bundle;
  final PracticeCheckpoint checkpoint;
  final bool loading, busy, needsSync, more;
  final String? error;
  final PracticeHint? hint;
}

final practiceControllerProvider = NotifierProvider.autoDispose
    .family<PracticeController, PracticeView, PracticeScope>(
      PracticeController.new,
    );

class PracticeController extends Notifier<PracticeView> {
  PracticeController(this.scope);
  final PracticeScope scope;
  late PracticeRepository _repo;
  CareerGoal? _goal;
  int _epoch = 0;
  @override
  PracticeView build() {
    _repo = ref.watch(practiceRepositoryProvider);
    _goal = ref.watch(goalProvider);
    final epoch = ++_epoch, repo = _repo, goal = _goal;
    if (goal == null || goal.id != scope.goalId) {
      return PracticeView(
        error: practiceMessage('goal_not_current'),
        needsSync: true,
      );
    }
    Future.microtask(() => _load(epoch, repo, goal));
    return const PracticeView(loading: true);
  }

  bool _valid(int epoch) => ref.mounted && epoch == _epoch;
  String _error(Object e) => e is ApiFailure
      ? practiceMessage(
          e.statusCode == 401 || e.statusCode == 403 ? 'forbidden' : e.code,
        )
      : 'Chưa xác nhận được trạng thái luyện tập. Vui lòng tải lại; không tạo câu mới để thay yêu cầu đang chờ.';
  Future<void> _load(
    int epoch,
    PracticeRepository repo,
    CareerGoal goal, {
    String? error,
    PracticeHint? hint,
  }) async {
    try {
      for (var read = 0; read < 2; read++) {
        final cp = await repo.checkpoint(scope),
            bundle = await repo.load(goal, scope, cp);
        final latest = await repo.checkpoint(scope);
        if (!cp.sameAs(latest)) continue;
        if (_valid(epoch)) {
          final currentHint = hint ?? state.hint, item = bundle.item;
          state = PracticeView(
            bundle: bundle,
            checkpoint: cp,
            error: error,
            more: bundle.history.length == 20,
            hint:
                currentHint != null &&
                    item != null &&
                    item.id == currentHint.itemId &&
                    item.current &&
                    item.status == 'ISSUED' &&
                    item.hintCount >= currentHint.count
                ? currentHint
                : null,
          );
        }
        return;
      }
      if (_valid(epoch)) {
        state = const PracticeView(
          error: 'Trạng thái đã thay đổi trong lúc tải. Vui lòng tải lại.',
          needsSync: true,
        );
      }
    } catch (e) {
      if (_valid(epoch)) {
        state = PracticeView(error: _error(e), needsSync: true);
      }
    }
  }

  Future<void> refresh() async {
    if (state.loading || state.busy || _goal == null) return;
    final hint = state.hint;
    state = PracticeView(loading: true, checkpoint: state.checkpoint);
    await _load(_epoch, _repo, _goal!, hint: hint);
  }

  bool get _blocked =>
      state.loading ||
      state.busy ||
      state.needsSync ||
      state.checkpoint.pending != null ||
      _goal?.id != scope.goalId;
  static String _key() {
    final rng = Random.secure();
    final b = List<int>.generate(16, (_) => rng.nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final s = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }

  bool allowed(
    PracticeBundle b,
    PracticeCommand command,
    String? argument,
    DateTime now,
  ) {
    final item = b.item;
    switch (command) {
      case PracticeCommand.report:
        return item != null && practiceReports.contains(argument);
      case PracticeCommand.complete:
        return b.taskUsable && {'STUDY', 'PRACTICE'}.contains(b.task.type);
      case PracticeCommand.generate:
        return b.taskUsable &&
            b.task.type == 'PRACTICE' &&
            {
              'ready',
              'practice_bank_unavailable_or_pending_review',
            }.contains(b.readiness.code) &&
            b.generation?.running != true &&
            (item?.status != 'ISSUED' || item!.expired(now));
      case PracticeCommand.issue:
        return b.taskUsable &&
            b.task.type == 'PRACTICE' &&
            b.readiness.ready &&
            (item?.status != 'ISSUED' || item!.expired(now));
      case PracticeCommand.answer:
        return b.taskUsable &&
            item?.canAnswer(now) == true &&
            item!.question!.choices.any((o) => o.id == argument);
      case PracticeCommand.hint:
        return b.taskUsable && item?.canAnswer(now) == true;
    }
  }

  Future<void> act(PracticeCommand command, {String? argument}) async {
    final old = state;
    if (_blocked || old.bundle == null) return;
    final now = ref.read(practiceClockProvider)();
    if (!allowed(old.bundle!, command, argument, now)) {
      if ({PracticeCommand.answer, PracticeCommand.hint}.contains(command) &&
          old.bundle!.item?.expired(now) == true) {
        state = PracticeView(
          bundle: old.bundle,
          checkpoint: old.checkpoint,
          error: practiceMessage('practice_item_expired'),
        );
      }
      return;
    }
    final epoch = _epoch, repo = _repo, goal = _goal!;
    state = PracticeView(
      bundle: old.bundle,
      checkpoint: old.checkpoint,
      busy: true,
      hint: old.hint,
    );
    try {
      final fresh = await repo.load(goal, scope, old.checkpoint);
      if (!_valid(epoch)) return;
      if (!allowed(
        fresh,
        command,
        argument,
        ref.read(practiceClockProvider)(),
      )) {
        state = PracticeView(
          bundle: fresh,
          checkpoint: old.checkpoint,
          error: 'Điều kiện nhiệm vụ hoặc câu hỏi đã thay đổi. Hãy kiểm tra trạng thái mới.',
        );
        return;
      }
      final itemCommand = {
        PracticeCommand.answer,
        PracticeCommand.hint,
        PracticeCommand.report,
      }.contains(command);
      final op = PracticeMutation(
        command,
        itemCommand ? fresh.item!.id : scope.taskId,
        _key(),
        argument: argument,
      );
      final cp = PracticeCheckpoint(
        itemId: old.checkpoint.itemId,
        jobId: old.checkpoint.jobId,
        reportId: old.checkpoint.reportId,
        reportItemId: old.checkpoint.reportItemId,
        pending: op,
      );
      if (!await repo.remember(scope, old.checkpoint, cp)) {
        if (_valid(epoch)) await _load(epoch, repo, goal);
        return;
      }
      if (_valid(epoch)) await _execute(epoch, repo, goal, op);
    } catch (e) {
      if (_valid(epoch)) {
        state = PracticeView(error: _error(e), needsSync: true);
      }
    }
  }

  Future<void> _execute(
    int epoch,
    PracticeRepository repo,
    CareerGoal goal,
    PracticeMutation op,
  ) async {
    try {
      final receipt = await repo.dispatch(scope, op);
      if (_valid(epoch)) await _load(epoch, repo, goal, hint: receipt?.hint);
    } catch (e) {
      if (_valid(epoch)) await _load(epoch, repo, goal, error: _error(e));
    }
  }

  Future<void> retry() async {
    if (state.loading ||
        state.busy ||
        state.needsSync ||
        state.checkpoint.pending == null ||
        state.checkpoint.attempts >= 3 ||
        _goal?.id != scope.goalId) {
      return;
    }
    final op = state.checkpoint.pending!;
    state = PracticeView(
      bundle: state.bundle,
      checkpoint: state.checkpoint,
      busy: true,
      hint: state.hint,
    );
    await _execute(_epoch, _repo, _goal!, op);
  }

  Future<void> selectItem(String id) async {
    if (_blocked ||
        !state.bundle!.history.any(
          (row) => row.id == id && row.taskId == scope.taskId,
        )) {
      return;
    }
    final old = state, epoch = _epoch, repo = _repo, goal = _goal!;
    state = PracticeView(loading: true, checkpoint: old.checkpoint);
    try {
      await repo.remember(
        scope,
        old.checkpoint,
        PracticeCheckpoint(
          itemId: id,
          jobId: old.checkpoint.jobId,
          reportId: old.checkpoint.reportId,
          reportItemId: old.checkpoint.reportItemId,
        ),
      );
      if (_valid(epoch)) await _load(epoch, repo, goal);
    } catch (e) {
      if (_valid(epoch)) {
        state = PracticeView(error: _error(e), needsSync: true);
      }
    }
  }

  Future<void> moreHistory() async {
    if (_blocked || !state.more || state.bundle!.history.isEmpty) return;
    final old = state, b = old.bundle!, epoch = _epoch, repo = _repo;
    state = PracticeView(
      bundle: b,
      checkpoint: old.checkpoint,
      busy: true,
      hint: old.hint,
      more: true,
    );
    try {
      final rows = await repo.history(scope.goalId, cursor: b.history.last.id);
      if (!_valid(epoch)) return;
      if (rows.any((r) => b.history.any((old) => old.id == r.id))) {
        throw const FormatException('Repeated history page');
      }
      state = PracticeView(
        bundle: PracticeBundle(
          plan: b.plan,
          task: b.task,
          skillName: b.skillName,
          prerequisitesMet: b.prerequisitesMet,
          readiness: b.readiness,
          history: List.unmodifiable([...b.history, ...rows]),
          item: b.item,
          generation: b.generation,
        ),
        checkpoint: old.checkpoint,
        hint: old.hint,
        more: rows.length == 20,
      );
    } catch (e) {
      if (_valid(epoch)) {
        state = PracticeView(
          bundle: b,
          checkpoint: old.checkpoint,
          error: _error(e),
          hint: old.hint,
          more: true,
        );
      }
    }
  }
}
