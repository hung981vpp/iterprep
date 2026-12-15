import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/auth/domain/auth_repository.dart';
import 'package:iterprep/features/practice/data/api_practice_repository.dart';
import 'package:iterprep/features/practice/domain/practice.dart';

import 'practice_test_support.dart';

Future<void> stage(PracticeHarness h, PracticeMutation op) async {
  final repo = h.repository(), old = await h.repository().checkpoint(scope);
  expect(
    await repo.remember(
      scope,
      old,
      PracticeCheckpoint(
        itemId: old.itemId,
        jobId: old.jobId,
        reportId: old.reportId,
        reportItemId: old.reportItemId,
        pending: op,
      ),
    ),
    isTrue,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('safe practice parser drops answer key and explanation before accepted answer', () {
    final raw = practiceFixture()['issued'];
    raw['feedback'] = practiceFixture()['answered']['feedback'];
    raw['correct_option'] = 'CANARY';
    raw['question']['correct_option'] = 'CANARY';
    final item = ApiPracticeRepository.parseItem(raw);
    expect(item.feedback, isNull);
    expect(item.status, 'ISSUED');
    expect(item.question!.choices.map((c) => c.id), [
      'stable-six',
      'stable-three',
      'stable-none',
    ]);
  });
  test('ANSWERED feedback preserves backend correctness and sources without regrading', () {
    final raw = practiceFixture()['answered'];
    raw['feedback']['is_correct'] = false;
    final item = ApiPracticeRepository.parseItem(raw);
    expect(item.feedback!.correct, isFalse);
    expect(item.feedback!.correctOption, 'stable-six');
    expect(item.feedback!.sources.single.locator, contains('mục 2.1'));
  });
  test(
    'VOID never exposes feedback even if response has extra historical fields',
    () {
      final raw = practiceFixture()['answered'];
      raw['status'] = 'VOID';
      expect(ApiPracticeRepository.parseItem(raw).feedback, isNull);
    },
  );
  for (final invalid in [
    'mode',
    'duplicate',
    'ability',
    'progress',
    'option',
  ]) {
    test('malformed practice $invalid fails closed', () {
      final raw = practiceFixture()['answered'];
      switch (invalid) {
        case 'mode':
          raw['mode'] = 'ASSESSMENT';
        case 'duplicate':
          raw['question']['options'].add(raw['question']['options'][0]);
        case 'ability':
          raw['feedback']['ability_updated'] = true;
        case 'progress':
          raw['feedback']['progress']['correct'] = -1;
        case 'option':
          raw['feedback']['correct_option'] = 'not-issued';
      }
      expect(() => ApiPracticeRepository.parseItem(raw), throwsFormatException);
    });
  }
  test(
    'authenticated read checks current goal, framework and plan/task/item pins',
    () async {
      final h = await harness();
      await h.seed();
      final repo = h.repository(), cp = await h.repository().checkpoint(scope);
      final b = await repo.load(goal, scope, cp);
      expect(b.plan.id, scope.planId);
      expect(b.task.id, scope.taskId);
      expect(b.item!.id, fixtureId(60));
      expect(b.skillName, 'SQL quan hệ');
      expect(b.task.practiceCriteria!.minAnswers, 3);
      expect(b.prerequisitesMet, isTrue);
      expect(h.posts, isEmpty);
      for (final r in h.adapter.requests) {
        expect(r.headers['Authorization'], 'Bearer test-access-token');
        expect(r.method, 'GET');
      }
    },
  );
  for (final wrong in ['goal', 'plan', 'task', 'skill', 'item']) {
    test('wrong $wrong scope is rejected', () async {
      final h = await harness();
      await h.seed();
      switch (wrong) {
        case 'goal':
          h.f['plan']['goal_id'] = fixtureId(99);
        case 'plan':
          h.f['plan']['id'] = fixtureId(99);
        case 'task':
          h.f['plan']['tasks'][1]['id'] = fixtureId(99);
        case 'skill':
          h.items[fixtureId(60)]!['question']['skill_id'] = fixtureId(99);
        case 'item':
          h.items[fixtureId(60)]!['id'] = fixtureId(99);
      }
      final repo = h.repository();
      await expectLater(
        repo.load(goal, scope, await repo.checkpoint(scope)),
        throwsFormatException,
      );
      expect(h.posts, isEmpty);
    });
  }
  for (final command in PracticeCommand.values) {
    test(
      '$command keeps exact authenticated wire body and idempotency key',
      () async {
        final h = await harness();
        await h.seed();
        final repo = h.repository();
        if (command == PracticeCommand.complete) {
          h.plan['tasks'][1]['progress'] = {
            'answered': 3,
            'qualifying_answers': 3,
            'correct': 3,
            'accuracy': 1.0,
          };
        }
        final target =
            {
              PracticeCommand.generate,
              PracticeCommand.issue,
              PracticeCommand.complete,
            }.contains(command)
            ? scope.taskId
            : fixtureId(60);
        final arg = switch (command) {
          PracticeCommand.generate => 'CHALLENGING',
          PracticeCommand.answer => 'stable-three',
          PracticeCommand.report => practiceReports.first,
          _ => null,
        };
        final op = PracticeMutation(
          command,
          target,
          fixtureId(80),
          argument: arg,
        );
        await stage(h, op);
        await repo.dispatch(scope, op);
        final request = h.posts.single;
        expect(request.headers['Idempotency-Key'], fixtureId(80));
        expect(request.headers['Authorization'], 'Bearer test-access-token');
        expect(request.path, switch (command) {
          PracticeCommand.generate => 'tasks/$target/practice-generations',
          PracticeCommand.issue => 'practice-items',
          PracticeCommand.complete => 'tasks/$target/complete',
          PracticeCommand.answer => 'practice-items/$target/answer',
          PracticeCommand.hint => 'practice-items/$target/hint',
          PracticeCommand.report => 'practice-items/$target/reports',
        });
        expect(request.data, switch (command) {
          PracticeCommand.generate => {'difficulty': 'CHALLENGING'},
          PracticeCommand.issue => {'task_id': scope.taskId},
          PracticeCommand.answer => {'option_id': 'stable-three'},
          PracticeCommand.report => {'reason': practiceReports.first},
          _ => {},
        });
        final cp = await repo.checkpoint(scope);
        expect(cp.pending, isNull);
      },
    );
  }
  test('history uses raw global cursor while UI may filter a task', () async {
    final h = await harness();
    await h.repository().history(scope.goalId, cursor: fixtureId(77));
    expect(h.adapter.requests.single.queryParameters, {
      'limit': 20,
      'cursor': fixtureId(77),
    });
  });
  test('practice journal stores pins and bounded args, no question/key/hint/provider content', () async {
    final h = await harness(),
        op = PracticeMutation(
          PracticeCommand.generate,
          scope.taskId,
          fixtureId(80),
          argument: 'STANDARD',
        );
    await stage(h, op);
    final repo = h.repository(), cp = await h.repository().checkpoint(scope);
    expect(cp.pending!.sameAs(op), isTrue);
    expect(cp.revision, 1);
    final raw = h.preferences.getString(h.preferences.getKeys().single)!;
    for (final secret in [
      'stem',
      'options',
      'correct_option',
      'feedback',
      'token',
      'hint',
    ]) {
      expect(raw, isNot(contains(secret)));
    }
    expect(
      (await h.repository(user: 'other-user').checkpoint(scope)).pending,
      isNull,
    );
    expect((await repo.checkpoint(studyScope)).pending, isNull);
  });
  test('corrupt journal cannot reset retry identity', () async {
    final h = await harness();
    await h.preferences.setString(
      'iterprep.practice.v1.learner-1.${scope.key}',
      jsonEncode({
        'version': 1,
        'attempts': 0,
        'revision': 0,
        'pending': {'command': 'issue', 'target': scope.taskId, 'key': 'bad'},
      }),
    );
    await expectLater(h.repository().checkpoint(scope), throwsFormatException);
    expect(h.posts, isEmpty);
  });
  for (final status in [401, 403, 503]) {
    test('HTTP $status withholds unsafe upstream details', () async {
      final h = await harness();
      h.onGet = (_) => jsonResponse({
        'detail': {
          'code': status == 503 ? 'learning_unavailable' : 'forbidden',
          'message': 'PRIVATE CANARY',
        },
      }, status: status);
      await expectLater(
        h.repository().load(goal, scope, const PracticeCheckpoint()),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.message,
            'sanitized',
            isNot(contains('CANARY')),
          ),
        ),
      );
      expect(h.posts, isEmpty);
    });
  }
  test('late authenticated read after logout is rejected', () async {
    final h = await harness();
    final response = Completer<dynamic>();
    h.onGet = (_) => null;
    final sent = Completer<void>();
    h.onPost = (r) {
      sent.complete();
      return response.future.then((v) => jsonResponse(v));
    };
    final op = PracticeMutation(
      PracticeCommand.issue,
      scope.taskId,
      fixtureId(80),
    );
    await stage(h, op);
    final future = h.repository().dispatch(scope, op);
    final checked = expectLater(future, throwsA(isA<ApiFailure>()));
    await sent.future;
    h.auth.emit(const AuthSnapshot());
    response.complete(h.f['issued']);
    await checked;
    expect(
      (await h.repository().checkpoint(scope)).pending!.sameAs(op),
      isTrue,
    );
  });
}
