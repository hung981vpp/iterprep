import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/preferences_provider.dart';
import 'data/api_practice_repository.dart';
import 'data/practice_journal.dart';
import 'domain/practice_repository.dart';

final practiceRepositoryProvider = Provider<PracticeRepository>(
  (ref) => ApiPracticeRepository(
    ref.watch(apiClientProvider),
    PracticeJournal(
      ref.watch(preferencesProvider),
      ref.watch(apiUserIdProvider) ?? 'signed-out',
    ),
  ),
);
final practiceClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);
