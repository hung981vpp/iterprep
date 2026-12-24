import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep_admin/features/content/presentation/target_fields.dart';
import 'package:iterprep_admin/features/content/domain/content_models.dart';
import 'package:iterprep_admin/app/router.dart';

import '../support/fixtures.dart';

void main() {
  testWidgets(
    'Draft criteria, coverage and unknown target are visible without publication',
    (tester) async {
      final api = FixtureApi();
      final frame = api.frames.first;
      frame['skills'] = [
        {
          ...Map<String, dynamic>.from((frame['skills'] as List).first as Map),
          'target_theta': null,
        },
      ];
      frame['review_content'] = {
        'summary': 'Fixture only: target not yet established',
        'weight_basis': 'Fixture weight basis',
        'coverage_note': 'Fixture coverage only',
        'criteria': [
          {
            'id': 'C1',
            'title': 'Fixture criterion',
            'skill_name': 'SQL',
            'expected': 'Explain a left join',
            'not_yet': 'Drops unmatched rows',
            'coverage': 'Two fixture questions',
            'gap': 'Missing a new family',
            'questions': [],
          },
        ],
      };
      final adapter = Adapter(api.respond);
      final container = await mountAdmin(
        tester,
        auth: FakeAuth()..login(),
        adapter: adapter,
      );
      container.read(routerProvider).go('/frameworks/frame-1');
      await tester.pumpAndSettle();
      expect(find.text('C1 · Fixture criterion'), findsOneWidget);
      expect(find.text('Two fixture questions'), findsOneWidget);
      expect(find.text('Missing a new family'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );
  test('Draft blank target stays null rather than zero or the string null', () {
    final target = TargetDraft(
      'fixture',
      'Fixture',
      initial: const SkillTarget(skillId: 'fixture', weight: 4, theta: null),
    );
    addTearDown(target.dispose);
    expect(target.theta.text, isEmpty);
    expect(target.parse()!.theta, isNull);
    target.theta.text = 'not a target';
    expect(target.parse(), isNull);
    target.theta.text = '0';
    expect(target.parse()!.theta, 0);
  });
}
