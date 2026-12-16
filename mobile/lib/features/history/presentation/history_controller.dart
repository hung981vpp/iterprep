import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../assessment/domain/reassessment.dart';
import '../../assessment/reassessment_providers.dart';
import '../../career/career.dart';
import '../../assessment/presentation/reassessment_controller.dart'
    show reassessmentMessage;

class HistoryView {
  const HistoryView({
    this.rows = const [],
    this.names = const {},
    this.selected,
    this.loading = false,
    this.busy = false,
    this.more = false,
    this.error,
  });
  final List<AssessmentHistoryEntry> rows;
  final Map<String, String> names;
  final AssessmentRecord? selected;
  final bool loading, busy, more;
  final String? error;
}

final assessmentHistoryProvider =
    NotifierProvider.autoDispose<AssessmentHistoryController, HistoryView>(
      AssessmentHistoryController.new,
    );

class AssessmentHistoryController extends Notifier<HistoryView> {
  int _epoch = 0;
  @override
  HistoryView build() {
    final repo = ref.watch(reassessmentRepositoryProvider),
        goal = ref.watch(goalProvider),
        epoch = ++_epoch;
    if (goal?.id == null) return const HistoryView();
    Future.microtask(() => _load(epoch, repo, goal!));
    return const HistoryView(loading: true);
  }

  bool _valid(int e) => ref.mounted && e == _epoch;
  String _error(Object e) => e is ApiFailure
      ? reassessmentMessage(e.code)
      : 'Chưa đọc được lịch sử. Vui lòng thử lại.';
  Future<void> _load(
    int e,
    ReassessmentRepository repo,
    CareerGoal goal,
  ) async {
    try {
      final rows = await repo.history(goal.id!);
      if (_valid(e)) state = HistoryView(rows: rows, more: rows.length == 20);
    } catch (error) {
      if (_valid(e)) state = HistoryView(error: _error(error));
    }
  }

  Future<void> refresh() async {
    if (state.loading || state.busy) return;
    final goal = ref.read(goalProvider);
    if (goal?.id == null) return;
    state = const HistoryView(loading: true);
    await _load(_epoch, ref.read(reassessmentRepositoryProvider), goal!);
  }

  Future<void> more() async {
    if (state.loading || state.busy || !state.more || state.rows.isEmpty) {
      return;
    }
    final old = state,
        e = _epoch,
        goal = ref.read(goalProvider),
        repo = ref.read(reassessmentRepositoryProvider);
    state = HistoryView(
      rows: old.rows,
      selected: old.selected,
      more: true,
      busy: true,
    );
    try {
      final rows = await repo.history(goal!.id!, cursor: old.rows.last.id);
      if (!_valid(e)) return;
      if (rows.any((r) => old.rows.any((o) => o.id == r.id))) {
        throw const FormatException('Repeated page');
      }
      state = HistoryView(
        rows: List.unmodifiable([...old.rows, ...rows]),
        selected: old.selected,
        more: rows.length == 20,
      );
    } catch (error) {
      if (_valid(e)) {
        state = HistoryView(
          rows: old.rows,
          selected: old.selected,
          more: true,
          error: _error(error),
        );
      }
    }
  }

  Future<void> select(String id) async {
    if (state.loading || state.busy || !state.rows.any((r) => r.id == id)) {
      return;
    }
    final old = state,
        e = _epoch,
        goal = ref.read(goalProvider),
        repo = ref.read(reassessmentRepositoryProvider);
    state = HistoryView(rows: old.rows, more: old.more, busy: true);
    try {
      final record = await repo.record(goal!.id!, id);
      if (_valid(e)) {
        state = HistoryView(rows: old.rows, more: old.more, selected: record);
      }
    } catch (error) {
      if (_valid(e)) {
        state = HistoryView(
          rows: old.rows,
          more: old.more,
          error: _error(error),
        );
      }
    }
  }
}
