import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../career/career.dart';
import '../assessment_providers.dart';
import '../domain/assessment_repository.dart';
import '../domain/assessment_session.dart';
import '../domain/reassessment.dart';
import 'readiness_controller.dart';

class AssessmentView {
  const AssessmentView({
    this.session,
    this.identity,
    this.loading = false,
    this.busy = false,
    this.error,
    this.retryPending = false,
    this.needsSync = false,
  });
  final AssessmentSession? session;
  final AssessmentHistoryEntry? identity;
  final bool loading, busy, retryPending, needsSync;
  final String? error;
}

final assessmentSessionProvider =
    NotifierProvider.autoDispose<AssessmentSessionController, AssessmentView>(
      AssessmentSessionController.new,
    );

class AssessmentSessionController extends Notifier<AssessmentView> {
  late AssessmentRepository _repo;
  int _epoch = 0;
  Future<AssessmentSession> Function()? _pending;
  String? _syncId;
  @override
  AssessmentView build() {
    _repo = ref.watch(assessmentRepositoryProvider);
    ref.watch(goalProvider);
    _epoch++;
    _pending = null;
    _syncId = null;
    final epoch = _epoch;
    Future.microtask(() => _load(epoch));
    return const AssessmentView(loading: true);
  }

  bool _valid(int epoch) => ref.mounted && epoch == _epoch;
  String _message(Object error) => error is ApiFailure
      ? error.message
      : 'Chưa tải được phiên đánh giá. Vui lòng thử lại.';

  Future<void> _load(int epoch) async {
    try {
      final s = _syncId == null
          ? await _repo.current()
          : await _repo.get(_syncId!);
      if (!_valid(epoch)) return;
      final identity = s == null ? null : await _repo.identity(s);
      if (!_valid(epoch)) return;
      _syncId = null;
      state = AssessmentView(
        session: s,
        identity: identity,
        retryPending: _pending != null,
      );
    } catch (e) {
      if (_valid(epoch)) {
        state = AssessmentView(
          session: state.session,
          identity: state.identity,
          error: _message(e),
          retryPending: _pending != null,
          needsSync: true,
        );
      }
    }
  }

  Future<void> refresh() async {
    if (state.busy || state.loading) return;
    _syncId = state.session?.id ?? _syncId;
    state = AssessmentView(
      session: state.session,
      identity: state.identity,
      loading: true,
      retryPending: _pending != null,
    );
    await _load(_epoch);
  }

  Future<void> returnToCurrent() async {
    if (state.session?.terminal != true ||
        state.loading ||
        state.busy ||
        _pending != null) {
      return;
    }
    _syncId = null;
    state = const AssessmentView(loading: true);
    ref.invalidate(readinessProvider);
    await _load(_epoch);
  }

  static String _key() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final s = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }

  Future<void> start(String goalId) async {
    if (state.session != null && !state.session!.terminal) return;
    final key = _key();
    await _run(() => _repo.start(goalId, key));
  }

  Future<void> answer(String optionId) async {
    final s = state.session, q = state.session?.question;
    if (s == null ||
        s.status != 'ACTIVE' ||
        q == null ||
        !q.options.any((o) => o.id == optionId)) {
      return;
    }
    final key = _key();
    await _run(() => _repo.answer(s.id, q.itemId, optionId, key));
  }

  Future<void> transition(String action) async {
    final s = state.session;
    if (s == null || s.terminal) return;
    final key = _key();
    await _run(() => _repo.transition(s.id, action, key));
  }

  Future<void> retry() async {
    if (_pending == null || state.busy || state.loading) return;
    await _execute(_epoch);
  }

  Future<void> _run(Future<AssessmentSession> Function() action) async {
    if (state.loading || state.busy || state.needsSync || _pending != null) {
      return;
    }
    _pending = action;
    await _execute(_epoch);
  }

  Future<void> _execute(int epoch) async {
    state = AssessmentView(
      session: state.session,
      identity: state.identity,
      busy: true,
    );
    try {
      final receipt = await _pending!();
      if (!_valid(epoch)) return;
      _pending = null;
      _syncId = receipt.id;
      state = AssessmentView(session: receipt, loading: true, needsSync: true);
      // Receipts acknowledge a mutation; GET is the current consistent snapshot.
      await _load(epoch);
    } catch (e) {
      if (!_valid(epoch)) return;
      if (e is ApiFailure && e.isDefinitiveRejection) {
        _pending = null;
        _syncId = null;
        ref.invalidate(readinessProvider);
        await _load(epoch);
        if (!_valid(epoch)) return;
        state = AssessmentView(
          session: state.session,
          identity: state.identity,
          error: _message(e),
          needsSync: state.needsSync,
        );
      } else {
        state = AssessmentView(
          session: state.session,
          identity: state.identity,
          error: _message(e),
          retryPending: true,
        );
      }
    }
  }
}
