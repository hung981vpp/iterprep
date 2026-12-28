import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/assistant/assistant_providers.dart';
import 'package:iterprep/features/assistant/domain/assistant_repository.dart';

class RepositoryFixture implements AssistantRepository {
  final ids = <String>[];
  bool fail = true;
  @override
  Future<String> send(String id, List<ChatMessage> messages) async {
    ids.add(id);
    if (fail) throw const AssistantFailure('SYNTHETIC lost response');
    return 'SYNTHETIC actual reply';
  }
}

void main() {
  test('Resubmission reuses the request ID after an unknown outcome', () async {
    final repository = RepositoryFixture();
    final container = ProviderContainer(
      overrides: [
        assistantRepositoryProvider.overrideWithValue(repository),
        apiUserIdProvider.overrideWithValue('synthetic-user'),
      ],
    );
    final subscription = container.listen(
      assistantControllerProvider,
      (_, _) {},
    );
    addTearDown(subscription.close);
    addTearDown(container.dispose);
    final controller = container.read(assistantControllerProvider.notifier);
    expect(await controller.send('SYNTHETIC input'), isFalse);
    expect(container.read(assistantControllerProvider).canRetry, isTrue);
    repository.fail = false;
    expect(await controller.send('SYNTHETIC input'), isTrue);
    expect(repository.ids.length, 2);
    expect(repository.ids.first, repository.ids.last);
    final state = container.read(assistantControllerProvider);
    expect(state.messages.map((m) => m.role), ['user', 'assistant']);
    expect(state.messages.last.text, 'SYNTHETIC actual reply');
    expect(state.error, isNull);
  });
}
