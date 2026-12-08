import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/preview_assessment_repository.dart';
import 'domain/assessment_repository.dart';

final assessmentRepositoryProvider = Provider<AssessmentRepository>(
  (ref) => PreviewAssessmentRepository(),
);
