import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/admin_api.dart';
import 'domain/question_models.dart';
import 'data/api_question_repository.dart';

final questionRepositoryProvider = Provider<QuestionRepository>(
  (ref) => ApiQuestionRepository(ref.watch(adminApiProvider)),
);
final questionPageProvider = FutureProvider.autoDispose
    .family<QuestionPage, QuestionQuery>(
      (ref, query) => ref.watch(questionRepositoryProvider).page(query),
      retry: (n, e) => null,
    );
final questionProvider = FutureProvider.autoDispose
    .family<QuestionItem, String>(
      (ref, id) => ref.watch(questionRepositoryProvider).get(id),
      retry: (n, e) => null,
    );

class QuestionCommandState {
  const QuestionCommandState({this.busy = false, this.error});
  final bool busy;
  final String? error;
}

final questionCommandsProvider =
    NotifierProvider.autoDispose<QuestionCommands, QuestionCommandState>(
      QuestionCommands.new,
    );

class QuestionCommands extends Notifier<QuestionCommandState> {
  @override
  QuestionCommandState build() {
    ref.watch(questionRepositoryProvider);
    return const QuestionCommandState();
  }

  Future<QuestionItem?> _run(
    Future<QuestionItem> Function(QuestionRepository) operation,
  ) async {
    if (state.busy) return null;
    final repository = ref.read(questionRepositoryProvider);
    state = const QuestionCommandState(busy: true);
    try {
      final item = await operation(repository);
      if (!ref.mounted ||
          !identical(repository, ref.read(questionRepositoryProvider))) {
        return null;
      }
      ref.invalidate(questionPageProvider);
      ref.invalidate(questionProvider);
      state = const QuestionCommandState();
      return item;
    } catch (error) {
      if (ref.mounted &&
          identical(repository, ref.read(questionRepositoryProvider))) {
        state = QuestionCommandState(
          error: error is ApiFailure
              ? error.message
              : 'Chưa hoàn tất thao tác. Bạn thử lại nhé.',
        );
      }
      return null;
    }
  }

  Future<QuestionItem?> save(QuestionDraft draft, {QuestionItem? previous}) =>
      _run((r) => r.save(draft, previous: previous));
  Future<QuestionItem?> action(
    QuestionItem item,
    String action, {
    ReviewDraft? review,
  }) => _run((r) => r.action(item, action, review: review));
}

final newQuestionFamilyProvider = Provider.autoDispose<String>(
  (ref) => ApiQuestionRepository.newId(),
);
