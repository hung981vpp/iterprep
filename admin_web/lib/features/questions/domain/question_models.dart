typedef QuestionQuery = ({
  String search,
  String? skill,
  String? technology,
  String? level,
  String? status,
  String? cursor,
});

class QuestionChoice {
  const QuestionChoice(
    this.id,
    this.text, {
    this.explanation = '',
    this.tag = '',
  });
  final String id, text, explanation, tag;
}

class QuestionSource {
  const QuestionSource({
    this.chunkId,
    this.url,
    this.title,
    this.licenseNote,
    this.locator,
    this.note,
  });
  final String? chunkId, url, title, licenseNote, locator, note;
}

class QuestionVersion {
  const QuestionVersion(this.id, this.version, this.status);
  final String id, status;
  final int version;
}

class QuestionReview {
  const QuestionReview(this.decision, this.reason, this.reviewer, this.date);
  final String decision, reason, reviewer, date;
}

class QuestionItem {
  const QuestionItem({
    required this.id,
    required this.questionKey,
    required this.familyKey,
    required this.version,
    required this.revision,
    required this.skillId,
    required this.skillName,
    required this.level,
    required this.technologies,
    required this.stem,
    required this.status,
    required this.origin,
    required this.scope,
    this.retired = false,
    this.kind = 'SINGLE_CHOICE',
    this.code,
    this.correct = '',
    this.explanation = '',
    this.choices = const [],
    this.sources = const [],
    this.history = const [],
    this.reviews = const [],
    this.parameterCount = 0,
    this.objective,
    this.expectedDifficulty,
    this.researchSkill,
    this.externalId,
  });
  final String id,
      questionKey,
      familyKey,
      skillId,
      skillName,
      level,
      stem,
      status,
      origin,
      scope,
      kind,
      correct,
      explanation;
  final String? code, objective, expectedDifficulty, researchSkill, externalId;
  final int version, revision, parameterCount;
  final bool retired;
  final List<String> technologies;
  final List<QuestionChoice> choices;
  final List<QuestionSource> sources;
  final List<QuestionVersion> history;
  final List<QuestionReview> reviews;
  bool get editable => !retired && (status == 'DRAFT' || status == 'REVISE');
}

class QuestionPage {
  const QuestionPage(this.items, this.cursor);
  final List<QuestionItem> items;
  final String? cursor;
}

class QuestionDraft {
  const QuestionDraft({
    required this.skillId,
    required this.level,
    required this.technologies,
    required this.familyKey,
    required this.stem,
    required this.choices,
    required this.correct,
    required this.explanation,
    required this.sources,
    this.code,
    this.objective,
    this.expectedDifficulty,
    this.researchSkill,
    this.externalId,
  });
  final String skillId, level, familyKey, stem, correct, explanation;
  final String? code, objective, expectedDifficulty, researchSkill, externalId;
  final List<String> technologies;
  final List<QuestionChoice> choices;
  final List<QuestionSource> sources;
  String? get error {
    if (skillId.isEmpty || technologies.isEmpty) {
      return 'Chọn kỹ năng và công nghệ.';
    }
    if (stem.trim().isEmpty || explanation.trim().isEmpty) {
      return 'Nhập câu hỏi và giải thích đáp án.';
    }
    if (choices.length < 2 ||
        choices.length > 8 ||
        choices.any((c) => c.text.trim().isEmpty)) {
      return 'Nhập từ 2 đến 8 phương án có nội dung.';
    }
    if (choices.map((c) => c.text.trim().toLowerCase()).toSet().length !=
        choices.length) {
      return 'Các phương án phải khác nhau.';
    }
    if (!choices.any((c) => c.id == correct)) return 'Chọn một đáp án đúng.';
    for (final s in sources) {
      if (s.chunkId != null) continue;
      final uri = Uri.tryParse(s.url ?? '');
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          (s.title ?? '').trim().isEmpty ||
          (s.licenseNote ?? '').trim().isEmpty) {
        return 'Nguồn cần tiêu đề, URL HTTPS và ghi chú sử dụng.';
      }
    }
    return null;
  }
}

class ReviewDraft {
  const ReviewDraft({
    required this.decision,
    required this.reason,
    required this.keyConfirmed,
    required this.sourceChecked,
    required this.familyChecked,
    required this.relevance,
    required this.clarity,
    required this.distractorQuality,
  });
  final String decision, reason;
  final bool keyConfirmed, sourceChecked, familyChecked;
  final int relevance, clarity, distractorQuality;
  String? get error => reason.trim().isEmpty
      ? 'Nhập nhận xét và căn cứ quyết định.'
      : decision == 'APPROVE' &&
            !(keyConfirmed && sourceChecked && familyChecked)
      ? 'Kiểm tra đáp án, nguồn và nhóm câu hỏi trước khi chấp nhận.'
      : null;
}

abstract interface class QuestionRepository {
  Future<QuestionPage> page(QuestionQuery query);
  Future<QuestionItem> get(String id);
  Future<QuestionItem> save(QuestionDraft draft, {QuestionItem? previous});
  Future<QuestionItem> action(
    QuestionItem item,
    String action, {
    ReviewDraft? review,
  });
}

const questionStatuses = {
  'DRAFT': 'Bản nháp',
  'IN_REVIEW': 'Chờ kiểm duyệt',
  'APPROVED': 'Đã duyệt nội dung',
  'REJECTED': 'Từ chối',
  'REVISE': 'Cần chỉnh sửa',
  'RETIRED': 'Ngừng sử dụng',
};
