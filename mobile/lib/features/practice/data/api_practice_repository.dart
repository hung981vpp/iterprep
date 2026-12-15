import '../../../core/network/api_client.dart';
import '../../career/domain/career_goal.dart';
import '../../learning/data/api_learning_repository.dart';
import '../../learning/domain/learning_plan.dart';
import '../domain/practice.dart';
import '../domain/practice_repository.dart';
import 'practice_journal.dart';

class ApiPracticeRepository implements PracticeRepository {
  ApiPracticeRepository(this.api, this.journal);
  final ApiClient api;
  final PracticeJournal journal;
  @override
  Future<PracticeCheckpoint> checkpoint(PracticeScope scope) =>
      journal.read(scope);
  @override
  Future<bool> remember(
    PracticeScope scope,
    PracticeCheckpoint expected,
    PracticeCheckpoint next,
  ) => journal.compareAndSet(scope, expected, next);
  @override
  Future<PracticeBundle> load(
    CareerGoal goal,
    PracticeScope scope,
    PracticeCheckpoint checkpoint,
  ) async {
    if (!goal.isCurrent ||
        goal.id != scope.goalId ||
        goal.frameworkId == null ||
        goal.version == null) {
      throw const ApiFailure(
        'Goal changed',
        code: 'goal_not_current',
        statusCode: 409,
      );
    }
    final raw =
        await api.request('catalog/frameworks/${goal.frameworkId}') as Map;
    if (raw['id'] != goal.frameworkId || raw['version'] != goal.version) {
      throw const FormatException('Framework mismatch');
    }
    final names = <String, String>{
      for (final skill in raw['skills'] as List)
        skill['id'] as String: skill['name'] as String,
    };
    final plan = ApiLearningRepository.parsePlan(
      await api.request('plans/${scope.planId}'),
    );
    if (plan.id != scope.planId || plan.goalId != scope.goalId) {
      throw const FormatException('Plan scope mismatch');
    }
    final index = plan.tasks.indexWhere((task) => task.id == scope.taskId);
    if (index < 0) throw const FormatException('Task not in plan');
    final task = plan.tasks[index], name = names[plan.tasks[index].skillId];
    if (name == null) throw const FormatException('Skill outside framework');
    final prerequisites = plan.tasks
        .take(index)
        .every((t) => t.status == 'COMPLETED');
    PracticeReadiness ready = PracticeReadiness(
      false,
      task.status == 'COMPLETED'
          ? 'task_already_completed'
          : 'practice_task_required',
    );
    if (task.type == 'PRACTICE') {
      final r =
          await api.request('tasks/${scope.taskId}/practice-readiness') as Map;
      ready = PracticeReadiness(r['ready'] as bool, r['code'] as String);
    }
    PracticeItem? item;
    if (checkpoint.itemId != null) {
      item = parseItem(
        await api.request('practice-items/${checkpoint.itemId}'),
      );
      if (item.id != checkpoint.itemId ||
          item.taskId != scope.taskId ||
          item.goalId != scope.goalId ||
          (item.question != null && item.question!.skillId != task.skillId)) {
        throw const FormatException('Item scope mismatch');
      }
    }
    PracticeGeneration? generation;
    if (checkpoint.jobId != null) {
      final r =
          await api.request('practice-generations/${checkpoint.jobId}') as Map;
      generation = PracticeGeneration(
        r['id'] as String,
        r['status'] as String,
        r['practice_ready'] as bool,
        r['reason'] as String,
        review: r['review_status'] as String?,
        validation: r['validation_status'] as String?,
      );
      if (generation.id != checkpoint.jobId ||
          !{
            'QUEUED',
            'RUNNING',
            'SUCCEEDED',
            'FALLBACK',
            'FAILED',
          }.contains(generation.status)) {
        throw const FormatException('Generation identity/status');
      }
    }
    return PracticeBundle(
      plan: plan,
      task: task,
      skillName: name,
      prerequisitesMet: prerequisites,
      readiness: ready,
      history: await history(scope.goalId),
      item: item,
      generation: generation,
    );
  }

  @override
  Future<List<PracticeHistory>> history(String goalId, {String? cursor}) async {
    final rows = await api.request(
      'goals/$goalId/practice-history',
      query: {'limit': 20, 'cursor': ?cursor},
    ) as List;
    return List.unmodifiable(
      rows.map((r) {
        final status = r['state'] as String, count = r['hint_count'] as int;
        if (!{'ISSUED', 'ANSWERED', 'VOID'}.contains(status) || count < 0) {
          throw const FormatException('Invalid history state');
        }
        return PracticeHistory(
          r['id'] as String,
          r['task_id'] as String,
          status,
          count,
          DateTime.parse(r['issued_at'] as String),
          correct: status == 'ANSWERED' ? r['is_correct'] as bool? : null,
        );
      }),
    );
  }

  @override
  Future<PracticeReceipt?> dispatch(
    PracticeScope scope,
    PracticeMutation request,
  ) => journal.singleFlight(scope, request, () async {
    PracticeJournal.validate(scope, request);
    final old = await checkpoint(scope);
    if (!request.sameAs(old.pending) || old.attempts >= 3) return null;
    if ({
          PracticeCommand.answer,
          PracticeCommand.hint,
          PracticeCommand.report,
        }.contains(request.command) &&
        old.itemId != request.target) {
      throw const FormatException('Pending item mismatch');
    }
    if (!await remember(
      scope,
      old,
      PracticeCheckpoint(
        itemId: old.itemId,
        jobId: old.jobId,
        reportId: old.reportId,
        reportItemId: old.reportItemId,
        pending: request,
        attempts: old.attempts + 1,
      ),
    )) {
      return null;
    }
    PracticeReceipt receipt;
    try {
      receipt = await _execute(scope, request);
    } on ApiFailure catch (e) {
      if (e.isDefinitiveRejection) {
        final latest = await checkpoint(scope);
        if (request.sameAs(latest.pending) &&
            latest.attempts == old.attempts + 1) {
          await remember(
            scope,
            latest,
            PracticeCheckpoint(
              itemId: latest.itemId,
              jobId: latest.jobId,
              reportId: latest.reportId,
              reportItemId: latest.reportItemId,
            ),
          );
        }
      }
      rethrow;
    }
    final latest = await checkpoint(scope);
    if (!request.sameAs(latest.pending)) return null;
    final issued = request.command == PracticeCommand.issue;
    final next = PracticeCheckpoint(
      itemId: receipt.item?.id ?? latest.itemId,
      jobId: receipt.jobId ?? latest.jobId,
      reportId: issued ? null : receipt.reportId ?? latest.reportId,
      reportItemId: issued
          ? null
          : receipt.reportId != null
          ? request.target
          : latest.reportItemId,
    );
    return await remember(scope, latest, next) ? receipt : null;
  });
  Future<PracticeReceipt> _execute(
    PracticeScope scope,
    PracticeMutation request,
  ) async {
    final id = request.target;
    final (path, body) = switch (request.command) {
      PracticeCommand.generate => (
        'tasks/$id/practice-generations',
        {'difficulty': request.argument},
      ),
      PracticeCommand.issue => ('practice-items', {'task_id': scope.taskId}),
      PracticeCommand.answer => (
        'practice-items/$id/answer',
        {'option_id': request.argument},
      ),
      PracticeCommand.hint => ('practice-items/$id/hint', <String, dynamic>{}),
      PracticeCommand.report => (
        'practice-items/$id/reports',
        {'reason': request.argument},
      ),
      PracticeCommand.complete => ('tasks/$id/complete', <String, dynamic>{}),
    };
    final raw = await api.request(
      path,
      method: 'POST',
      data: body,
      idempotencyKey: request.key,
    ) as Map;
    switch (request.command) {
      case PracticeCommand.generate:
        if (raw['kind'] != 'GENERATE' ||
            !{
              'QUEUED',
              'RUNNING',
              'SUCCEEDED',
              'FALLBACK',
              'FAILED',
            }.contains(raw['status'])) {
          throw const FormatException('Invalid generation receipt');
        }
        return PracticeReceipt(jobId: raw['id'] as String);
      case PracticeCommand.issue:
      case PracticeCommand.answer:
        final item = parseItem(raw);
        if (item.goalId != scope.goalId ||
            item.taskId != scope.taskId ||
            (request.command == PracticeCommand.answer && item.id != id)) {
          throw const FormatException('Wrong item receipt');
        }
        return PracticeReceipt(item: item);
      case PracticeCommand.complete:
        final plan = ApiLearningRepository.parsePlan(raw);
        if (plan.id != scope.planId ||
            plan.goalId != scope.goalId ||
            !plan.tasks.any((t) => t.id == scope.taskId)) {
          throw const FormatException('Wrong completion receipt');
        }
        return PracticeReceipt(plan: plan);
      case PracticeCommand.report:
        if (raw['practice_item_id'] != id || raw['status'] != 'OPEN') {
          throw const FormatException('Wrong report receipt');
        }
        return PracticeReceipt(reportId: raw['id'] as String);
      case PracticeCommand.hint:
        if (raw['id'] != id ||
            raw['status'] != 'ISSUED' ||
            raw['hint']['type'] != 'SOURCE_EXCERPT') {
          throw const FormatException('Wrong hint receipt');
        }
        return PracticeReceipt(
          hint: PracticeHint(
            id,
            raw['hint_count'] as int,
            raw['hint']['text'] as String,
            _source(raw['hint']['source']),
          ),
        );
    }
  }

  static LearningSource _source(dynamic r) => LearningSource(
    r['chunk_id'] as String,
    r['source_version_id'] as String,
    r['text_hash'] as String,
    r['locator'] as String,
  );
  static PracticeItem parseItem(dynamic raw) {
    final r = raw as Map, status = r['status'] as String;
    if (r['mode'] != 'PRACTICE' ||
        !{'ISSUED', 'ANSWERED', 'VOID'}.contains(status)) {
      throw const FormatException('Not practice item');
    }
    PracticeQuestion? question;
    if (r['question'] != null) {
      final q = r['question'] as Map,
          ids = <String>{},
          choices = <PracticeChoice>[];
      for (final choice in q['options'] as List) {
        final id = choice['id'] as String;
        if (!ids.add(id)) {
          throw const FormatException('Duplicate option identity');
        }
        choices.add(PracticeChoice(id, choice['text'] as String));
      }
      if (choices.length < 2) throw const FormatException('Invalid options');
      question = PracticeQuestion(
        q['stem'] as String,
        q['skill_id'] as String,
        List.unmodifiable(choices),
        code: q['code_snippet'] as String?,
      );
    }
    PracticeFeedback? feedback;
    if (status == 'ANSWERED' && r['feedback'] != null) {
      final f = r['feedback'] as Map, p = f['progress'] as Map;
      if (f['ability_updated'] != false) {
        throw const FormatException('Practice must not update ability');
      }
      final answered = p['answered'] as int,
          qualifying = p['qualifying_answers'] as int,
          correct = p['correct'] as int;
      if (answered < 0 ||
          qualifying < 0 ||
          correct < 0 ||
          qualifying > answered ||
          correct > qualifying) {
        throw const FormatException('Invalid server progress');
      }
      if (question != null &&
          ![
            f['selected_option'],
            f['correct_option'],
          ].every((id) => question!.choices.any((choice) => choice.id == id))) {
        throw const FormatException('Unknown feedback option');
      }
      feedback = PracticeFeedback(
        selected: f['selected_option'] as String,
        correctOption: f['correct_option'] as String,
        correct: f['is_correct'] as bool,
        explanation: f['explanation'] as String,
        sources: List.unmodifiable((f['sources'] as List).map(_source)),
        answered: answered,
        qualifying: qualifying,
        correctCount: correct,
      );
    }
    final hintCount = r['hint_count'] as int;
    if (hintCount < 0) throw const FormatException('Invalid hint count');
    return PracticeItem(
      id: r['id'] as String,
      goalId: r['goal_id'] as String,
      taskId: r['task_id'] as String,
      status: status,
      current: r['evidence_current'] as bool,
      hintCount: hintCount,
      reason: r['unavailable_reason'] as String?,
      question: question,
      feedback: feedback,
      expiresAt: r['expires_at'] == null
          ? null
          : DateTime.parse(r['expires_at'] as String),
    );
  }
}
