import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/preferences_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../../career/career.dart';
import '../../auth/auth_providers.dart';
import '../data/session_ownership.dart';
import '../domain/assessment_session.dart';
import '../domain/reassessment.dart';
import '../reassessment_providers.dart';
import 'reassessment_screen.dart';
import 'session_controller.dart';

final sessionGatewayProvider = FutureProvider.autoDispose
    .family<({ReassessmentScope? scope, bool eligible}), AssessmentSession>((
      ref,
      s,
    ) async {
      final api = ref.watch(apiClientProvider),
          owners = SessionOwnership(
            ref.watch(preferencesProvider),
            ref.watch(apiUserIdProvider) ?? 'signed-out',
          ),
          goal = ref.watch(goalProvider);
      final identity = await sessionIdentity(api, s);
      if (identity.mode != 'REASSESS') {
        throw const FormatException('Gateway identity changed');
      }
      final scope = await owners.resolve(api, s, identity);
      if (scope == null) return (scope: null, eligible: false);
      // Missing/stale plan never blocks recovery of an already owned journal.
      try {
        final plan = await api.request('plans/${scope.planId}') as Map;
        final active =
            await api.request('goals/${scope.goalId}/active-plan') as Map?;
        final tasks = plan['tasks'] as List;
        final index = tasks.indexWhere(
          (t) => t['id'] == scope.taskId && t['task_type'] == 'REASSESS',
        );
        final cp = await ref
            .read(reassessmentRepositoryProvider)
            .checkpoint(scope);
        final ownsSelected =
            cp.sessionId == s.id ||
            (cp.sessionId == null &&
                (!s.terminal ||
                    (index >= 0 && tasks[index]['reassessment_id'] == s.id)));
        final eligible =
            ownsSelected &&
            goal?.id == scope.goalId &&
            plan['id'] == scope.planId &&
            plan['goal_id'] == scope.goalId &&
            plan['assessment_id'] == scope.baselineId &&
            plan['usable'] == true &&
            plan['status'] == 'ACTIVE' &&
            active?['id'] == scope.planId &&
            index >= 0 &&
            tasks.take(index).every((t) => t['status'] == 'COMPLETED');
        return (scope: scope, eligible: eligible);
      } on ApiFailure catch (e) {
        if (!{404, 409}.contains(e.statusCode)) rethrow;
        return (scope: scope, eligible: false);
      }
    }, retry: (_, _) => null);

class SessionGateway extends ConsumerStatefulWidget {
  const SessionGateway({super.key, required this.session});
  final AssessmentSession session;
  @override
  ConsumerState<SessionGateway> createState() => _SessionGatewayState();
}

class _SessionGatewayState extends ConsumerState<SessionGateway> {
  bool busy = false;
  String? error;
  String _key() {
    final r = Random.secure(), b = List.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<void> recover(ReassessmentScope? scope, {required bool cancel}) async {
    if (busy) return;
    final s = widget.session,
        repo = ref.read(reassessmentRepositoryProvider),
        api = ref.read(apiClientProvider),
        auth = ref.read(authSessionProvider),
        owner = SessionOwnership(
          ref.read(preferencesProvider),
          ref.read(apiUserIdProvider) ?? 'signed-out',
        );
    if (cancel) {
      final accepted = await showCupertinoDialog<bool>(
        context: context,
        builder: (c) => CupertinoAlertDialog(
          title: const Text('Hủy phiên đánh giá lại?'),
          content: const Text(
            'Yêu cầu đang chờ phải được xác minh trước. Lịch sử được giữ nguyên.',
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Để sau'),
            ),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Xác nhận hủy'),
            ),
          ],
        ),
      );
      if (!mounted ||
          accepted != true ||
          !identical(auth, ref.read(authSessionProvider)) ||
          !identical(api, ref.read(apiClientProvider)) ||
          !identical(repo, ref.read(reassessmentRepositoryProvider))) {
        return;
      }
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final identity = await sessionIdentity(api, s);
      if (identity.mode != 'REASSESS') {
        throw const FormatException('Recovery identity');
      }
      if (scope != null) {
        await owner.claim(s.id, scope.key);
        final cp = await repo.checkpoint(scope);
        if (cp.pending != null) {
          if (cp.sessionId != s.id &&
              cp.pending!.target != s.id &&
              cp.pending!.assessmentId != s.id &&
              cp.pending!.action != ReassessmentAction.start) {
            throw StateError('Different pending session');
          }
          if (cancel) throw StateError('Resolve uncertain request first');
          if (cp.attempts >= 3) {
            throw const ApiFailure('Replay bound', code: 'replay_limit');
          }
          await repo.dispatch(scope, cp.pending!);
        } else if (cancel) {
          final op = ReassessmentMutation(
            ReassessmentAction.cancel,
            s.id,
            _key(),
          );
          if (await repo.remember(
            scope,
            cp,
            ReassessmentCheckpoint(sessionId: s.id, pending: op),
          )) {
            await repo.dispatch(scope, op);
          }
        }
      } else {
        final saved = await owner.recovery(s.id);
        if (!cancel && saved.pending == null) {
          throw StateError('No recovery pending');
        }
        if (saved.attempts >= 3) {
          throw const ApiFailure('Replay bound', code: 'replay_limit');
        }
        await owner.cancelUnbound(api, s, saved.pending ?? _key());
      }
    } catch (failure) {
      if (mounted) {
        error = failure is ApiFailure && failure.code == 'replay_limit'
            ? 'Đã đạt giới hạn 3 lần gửi. Giữ yêu cầu hiện tại và kiểm tra trạng thái với người quản lý.'
            : 'Chưa xác nhận được yêu cầu. Giữ nguyên thao tác đang chờ; tải lại hoặc thử lại để xác minh.';
      }
    }
    if (mounted) {
      setState(() => busy = false);
      ref.invalidate(assessmentSessionProvider);
      ref.invalidate(sessionGatewayProvider(s));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session, route = ref.watch(sessionGatewayProvider(s));
    return route.when(
      loading: () => const AppPage(
        title: 'Đang xác minh phiên.',
        compact: true,
        eyebrow: 'Đánh giá lại độc lập',
        children: [Center(child: CupertinoActivityIndicator())],
      ),
      error: (_, _) => AppPage(
        title: 'Chưa xác minh được phiên.',
        compact: true,
        children: [
          const Notice(
            'Không thực hiện đánh giá từ loại phiên hoặc phạm vi chưa xác minh.',
            tone: NoticeTone.error,
          ),
          const SizedBox(height: AppSpacing.lg),
          ActionButton(
            'Kiểm tra lại phiên',
            onPressed: () => ref.invalidate(assessmentSessionProvider),
          ),
        ],
      ),
      data: (owner) {
        final scope = owner.scope;
        if (owner.eligible && scope != null) {
          return ReassessmentScreen(
            planId: scope.planId,
            taskId: scope.taskId,
            sourceGoal: scope.goalId,
            baselineId: scope.baselineId,
          );
        }
        return AppPage(
          title: 'Phục hồi đánh giá lại',
          compact: true,
          eyebrow: 'Phiên khác mục tiêu hoặc lộ trình',
          children: [
            const Notice(
              'Phiên đã được xác minh là đánh giá lại. Lộ trình hiện không đủ điều kiện tiếp tục ở đây. Hãy xác minh yêu cầu đang chờ trước khi hủy; không mở một phiên đánh giá ban đầu thay thế.',
              tone: NoticeTone.warning,
            ),
            const SizedBox(height: AppSpacing.md),
            if (error != null) ...[
              Notice(error!, tone: NoticeTone.error),
              const SizedBox(height: AppSpacing.md),
            ],
            if (busy) ...[
              const Center(child: CupertinoActivityIndicator()),
              const SizedBox(height: AppSpacing.md),
            ],
            ActionButton(
              'Xác minh yêu cầu đang chờ',
              onPressed: busy ? null : () => recover(scope, cancel: false),
            ),
            const SizedBox(height: 12),
            ActionButton(
              'Hủy phiên đã xác minh',
              secondary: true,
              onPressed: busy || s.terminal
                  ? null
                  : () => recover(scope, cancel: true),
            ),
            const SizedBox(height: 12),
            ActionButton(
              'Về lộ trình học',
              secondary: true,
              onPressed: () => context.go('/learning'),
            ),
            const SizedBox(height: AppSpacing.md),
            ActionButton(
              'Lịch sử đánh giá',
              secondary: true,
              onPressed: () => context.push('/history'),
            ),
          ],
        );
      },
    );
  }
}
