enum CatalogKind { technology, skill }

class CatalogItem {
  const CatalogItem({
    required this.id,
    required this.code,
    required this.name,
    required this.active,
    this.description,
    this.misconceptions = const [],
  });
  final String id, code, name;
  final bool active;
  final String? description;
  final List<String> misconceptions;
}

class CareerRole {
  const CareerRole(this.id, this.name, this.active);
  final String id, name;
  final bool active;
}

class SkillTarget {
  const SkillTarget({
    required this.skillId,
    required this.weight,
    required this.theta,
    this.required = true,
    this.name = '',
  });
  final String skillId, name;
  final double weight;
  final double? theta;
  final bool required;
}

class ContentFramework {
  const ContentFramework({
    required this.id,
    required this.roleId,
    required this.role,
    required this.level,
    required this.technology,
    required this.technologyName,
    required this.version,
    required this.revision,
    required this.status,
    required this.skills,
    this.approvedBy,
    this.approvalNote,
    this.publishedAt,
    this.reviewContent = const {},
  });
  final String id, roleId, role, level, technology, technologyName, status;
  final int version, revision;
  final List<SkillTarget> skills;
  final String? approvedBy, approvalNote, publishedAt;
  final Map<String, dynamic> reviewContent;
  bool get draft => status == 'DRAFT';
}

class PublicationReport {
  const PublicationReport(this.revision, this.ready, this.issues);
  final int revision;
  final bool ready;
  final List<String> issues;
}

abstract interface class ContentRepository {
  Future<List<CareerRole>> roles();
  Future<List<CatalogItem>> catalog(CatalogKind kind);
  Future<CatalogItem> saveCatalog(
    CatalogKind kind, {
    String? id,
    required String code,
    required String name,
    String? description,
    List<String> misconceptions = const [],
    bool active = true,
  });
  Future<List<ContentFramework>> frameworks();
  Future<ContentFramework> framework(String id);
  Future<ContentFramework> createFramework(
    String roleId,
    String level,
    String technology,
    List<SkillTarget> skills,
  );
  Future<ContentFramework> updateSkills(
    ContentFramework frame,
    List<SkillTarget> skills,
  );
  Future<ContentFramework> clone(ContentFramework frame);
  Future<void> delete(ContentFramework frame);
  Future<PublicationReport> check(String id);
  Future<ContentFramework> publish(ContentFramework frame, String note);
  Future<ContentFramework> retire(ContentFramework frame);
}

const levelLabels = {
  'INTERN': 'Intern',
  'FRESHER': 'Fresher',
  'JUNIOR': 'Junior',
};
const statusLabels = {
  'DRAFT': 'Bản nháp',
  'PUBLISHED': 'Đã công bố',
  'RETIRED': 'Ngừng sử dụng',
};
