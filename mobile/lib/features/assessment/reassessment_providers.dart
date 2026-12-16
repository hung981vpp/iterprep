import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/preferences_provider.dart';
import 'data/api_reassessment_repository.dart';
import 'data/reassessment_journal.dart';
import 'domain/reassessment.dart';

final reassessmentRepositoryProvider = Provider<ReassessmentRepository>(
  (ref) => ApiReassessmentRepository(
    ref.watch(apiClientProvider),
    ReassessmentJournal(
      ref.watch(preferencesProvider),
      ref.watch(apiUserIdProvider) ?? 'signed-out',
    ),
  ),
);
