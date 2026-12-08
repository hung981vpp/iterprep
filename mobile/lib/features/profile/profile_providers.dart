import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/preferences_provider.dart';
import 'data/local_appearance_repository.dart';
import 'domain/appearance_repository.dart';

final appearanceRepositoryProvider = Provider<AppearanceRepository>(
  (ref) => LocalAppearanceRepository(ref.watch(preferencesProvider)),
);
