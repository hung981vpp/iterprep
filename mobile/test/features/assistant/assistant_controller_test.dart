import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iterprep/core/network/api_client.dart';
import 'package:iterprep/features/assistant/assistant_providers.dart';
import 'package:iterprep/features/assistant/domain/assistant_repository.dart';

class RepositoryFixture implements AssistantRepository {
  @override
  Stream<ChatUpdate> stream(
    String id,
    List<ChatMessage> messages, {
    Future<void>? cancelled,
  }) async* {
    yield ChatUpdate.complete(await send(id, messages));
  }

  final ids = <String>[];
  bool fail = true;
  bool terminal = false;
  @override
  Future<String> send(String id, List<ChatMessage> messages) async {
    ids.add(id);
    if (fail) {
      throw AssistantFailure('SYNTHETIC lost response', terminal: terminal);
    }
    return 'SYNTHETIC actual reply';
  }
}

class StreamingFixture implements AssistantRepository {
  final updates = StreamController<ChatUpdate>();
  @override
  Future<String> send(String id, List<ChatMessage> messages) =>
      throw UnimplementedError();
  @override
  Stream<ChatUpdate> stream(
    String id,
    List<ChatMessage> messages, {
    Future<void>? cancelled,
  }) => updates.stream;
}

void main() {
  test(
    'Stop keeps partial text, cancels source, and ignores late events',
    () async {
      final repository = StreamingFixture();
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
      final pending = controller.send('Synthetic question');
      repository.updates.add(const ChatUpdate.delta('Partial reply'));
      await Future<void>.delayed(Duration.zero);
      await controller.stop();
      final stopped = container.read(assistantControllerProvider);
      expect(stopped.stopped, isTrue);
      expect(stopped.busy, isFalse);
      expect(stopped.partialReply, 'Partial reply');
      expect(stopped.messages, isEmpty);
      repository.updates.add(const ChatUpdate.complete('Late completion'));
      expect(await pending, isFalse);
      expect(container.read(assistantControllerProvider), same(stopped));
      await repository.updates.close();
    },
  );

  test(
    'real deltas update a partial bubble without becoming conversation history',
    () async {
      final repository = StreamingFixture();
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
      final pending = container
          .read(assistantControllerProvider.notifier)
          .send('Synthetic question');
      repository.updates.add(const ChatUpdate.delta('Xin '));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(assistantControllerProvider).partialReply, 'Xin ');
      expect(container.read(assistantControllerProvider).busy, isTrue);
      expect(container.read(assistantControllerProvider).messages, isEmpty);
      repository.updates.add(const ChatUpdate.delta('chào'));
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(assistantControllerProvider).partialReply,
        'Xin chào',
      );
      repository.updates.add(const ChatUpdate.complete('Xin chào'));
      expect(await pending, isTrue);
      expect(
        container.read(assistantControllerProvider).messages.last.text,
        'Xin chào',
      );
      expect(container.read(assistantControllerProvider).partialReply, isEmpty);
      await repository.updates.close();
    },
  );

  test(
    'interrupted streaming retains partial text but never adds it to history',
    () async {
      final repository = StreamingFixture();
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
      final pending = container
          .read(assistantControllerProvider.notifier)
          .send('Synthetic question');
      repository.updates.add(const ChatUpdate.delta('Incomplete'));
      repository.updates.addError(
        const AssistantFailure('Synthetic interruption'),
      );
      expect(await pending, isFalse);
      final state = container.read(assistantControllerProvider);
      expect(state.messages, isEmpty);
      expect(state.partialReply, 'Incomplete');
      expect(state.busy, isFalse);
      expect(state.canRetry, isTrue);
      await repository.updates.close();
    },
  );

  test('A confirmed failed receipt allows a fresh manual send', () async {
    final repository = RepositoryFixture()..terminal = true;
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
    expect(container.read(assistantControllerProvider).canRetry, isFalse);
    expect(repository.ids.length, 1);
    repository.fail = false;
    expect(await controller.send('SYNTHETIC input'), isTrue);
    expect(repository.ids.length, 2);
    expect(repository.ids.first, isNot(repository.ids.last));
    expect(container.read(assistantControllerProvider).error, isNull);
  });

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
