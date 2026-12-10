import 'dart:convert';
import 'dart:math';

import '../../../core/network/admin_api.dart';
import '../domain/question_models.dart';

class ApiQuestionRepository implements QuestionRepository {
  ApiQuestionRepository(this.api);
  final AdminApi api;
  final _keys = <String, String>{};
  static const base = 'admin/questions';
  QuestionItem _item(Map q) {
    final meta = q['authoring_meta'] as Map? ?? {};
    final explanations = meta['explanation_distractors'] as Map? ?? {};
    final tags = q['distractor_tags'] as Map? ?? {};
    return QuestionItem(
      id: q['id'],
      questionKey: q['question_key'],
      familyKey: q['family_key'],
      version: q['version'],
      revision: q['revision'],
      skillId: q['skill_id'],
      skillName: q['skill_name'],
      level: q['level'],
      technologies: (q['technologies'] as List).cast<String>(),
      stem: q['stem'],
      status: q['review_status'],
      origin: q['origin'],
      scope: q['data_scope'],
      retired: q['retired_at'] != null,
      kind: q['kind'] ?? 'SINGLE_CHOICE',
      code: q['code_snippet'],
      correct: q['correct_option'] ?? '',
      explanation: q['explanation'] ?? '',
      objective: meta['knowledge_objective'],
      expectedDifficulty: meta['expected_difficulty'],
      researchSkill: meta['research_skill_code'],
      externalId: meta['external_id'],
      choices: [
        for (final c in q['options'] as List? ?? [])
          QuestionChoice(
            c['id'],
            c['text'],
            explanation: explanations[c['id']] ?? '',
            tag: tags[c['id']] ?? '',
          ),
      ],
      sources: [
        for (final s in q['references'] as List? ?? [])
          QuestionSource(
            chunkId: s['chunk_id'],
            url: s['reference_url'],
            title: s['title'],
            licenseNote: s['license_note'],
            locator: s['locator'],
            note: s['note'],
          ),
      ],
      history: [
        for (final h in q['history'] as List? ?? [])
          QuestionVersion(h['id'], h['version'], h['review_status']),
      ],
      reviews: [
        for (final r in q['reviews'] as List? ?? [])
          QuestionReview(
            r['decision'],
            r['reason'],
            r['reviewer_id'],
            r['created_at'],
          ),
      ],
      parameterCount: (q['parameters'] as List? ?? []).length,
    );
  }

  @override
  Future<QuestionPage> page(QuestionQuery query) async {
    final data = await api.request(
      base,
      query: {
        'limit': 30,
        'search': query.search,
        'skill_id': ?query.skill,
        'technology': ?query.technology,
        'level': ?query.level,
        'status': ?query.status,
        'cursor': ?query.cursor,
      },
    ) as Map;
    return QuestionPage([
      for (final q in data['items'] as List) _item(q),
    ], data['next_cursor']);
  }

  @override
  Future<QuestionItem> get(String id) async =>
      _item(await api.request('$base/$id') as Map);
  Map<String, dynamic> _body(QuestionDraft d) => {
    'skill_id': d.skillId,
    'level': d.level,
    'technologies': d.technologies,
    'kind': (d.code ?? '').trim().isEmpty
        ? 'SINGLE_CHOICE'
        : 'CODE_SINGLE_CHOICE',
    'stem': d.stem,
    'code_snippet': (d.code ?? '').trim().isEmpty ? null : d.code,
    'options': [
      for (final c in d.choices) {'id': c.id, 'text': c.text},
    ],
    'correct_option': d.correct,
    'explanation': d.explanation,
    'distractor_tags': {
      for (final c in d.choices)
        if (c.id != d.correct && c.tag.trim().isNotEmpty) c.id: c.tag,
    },
    'references': [
      for (final s in d.sources)
        {
          'chunk_id': s.chunkId,
          'reference_url': s.url,
          'title': s.title,
          'license_note': s.licenseNote,
          'locator': s.locator,
          'note': s.note,
        },
    ],
    'authoring_meta': {
      'knowledge_objective': d.objective,
      'expected_difficulty': d.expectedDifficulty,
      'research_skill_code': d.researchSkill,
      'external_id': d.externalId,
      'explanation_distractors': {
        for (final c in d.choices)
          if (c.explanation.trim().isNotEmpty) c.id: c.explanation,
      },
    },
  };
  Future<QuestionItem> _write(String path, String method, Map body) async {
    final signature = '$path:$method:${jsonEncode(body)}';
    final key = _keys.putIfAbsent(signature, newId);
    final receipt =
        await api.request(path, method: method, data: body, key: key) as Map;
    final confirmed = await get(receipt['id'] as String);
    _keys.remove(signature);
    return confirmed;
  }

  @override
  Future<QuestionItem> save(QuestionDraft draft, {QuestionItem? previous}) =>
      _write(
        previous == null ? base : '$base/${previous.id}',
        previous == null ? 'POST' : 'PUT',
        {
          ..._body(draft),
          if (previous == null)
            'family_key': draft.familyKey
          else
            'expected_revision': previous.revision,
        },
      );
  @override
  Future<QuestionItem> action(
    QuestionItem item,
    String action, {
    ReviewDraft? review,
  }) => _write('$base/${item.id}/$action', 'POST', {
    'expected_revision': item.revision,
    if (review != null) ...{
      'decision': review.decision,
      'reason': review.reason,
      'rubric': {
        'key_confirmed': review.keyConfirmed,
        'source_checked': review.sourceChecked,
        'family_checked': review.familyChecked,
        'relevance': review.relevance,
        'clarity': review.clarity,
        'distractor_quality': review.distractorQuality,
      },
    },
  });
  static String newId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final s = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }
}
