import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/preferences_provider.dart';
import 'data/api_learning_repository.dart';
import 'data/learning_journal.dart';
import 'domain/learning_repository.dart';

final learningRepositoryProvider = Provider<LearningRepository>(
  (ref) => ApiLearningRepository(
    ref.watch(apiClientProvider),
    LearningJournal(
      ref.watch(preferencesProvider),
      ref.watch(apiUserIdProvider) ?? 'signed-out',
    ),
  ),
);
