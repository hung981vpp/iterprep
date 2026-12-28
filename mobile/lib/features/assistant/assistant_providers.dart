import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import 'data/remote_assistant_repository.dart';
import 'domain/assistant_repository.dart';

final assistantRepositoryProvider = Provider<AssistantRepository>(
  (ref) => RemoteAssistantRepository(ref.watch(apiClientProvider)),
);

class AssistantState {
  const AssistantState({
    this.messages = const [],
    this.pending,
    this.busy = false,
    this.error,
    this.canRetry = false,
    this.partialReply = '',
    this.stopped = false,
  });
  final List<ChatMessage> messages;
  final ChatMessage? pending;
  final bool busy, canRetry;
  final String? error;
  final String partialReply;
  // Existing in-memory snapshots can predate this field after hot reload.
  final bool? stopped;
}

final assistantControllerProvider =
    NotifierProvider.autoDispose<AssistantController, AssistantState>(
      AssistantController.new,
    );

class AssistantController extends Notifier<AssistantState> {
  String? _requestId;
  List<ChatMessage>? _request;
  int _generation = 0;
  StreamIterator<ChatUpdate>? _activeStream;
  Completer<void>? _cancelRequest;

  @override
  AssistantState build() {
    ref.watch(assistantRepositoryProvider);
    ref.watch(apiUserIdProvider);
    _requestId = null;
    _request = null;
    ref.onDispose(() {
      _generation++;
      if (_cancelRequest?.isCompleted == false) _cancelRequest!.complete();
      _activeStream?.cancel();
    });
    return const AssistantState();
  }

  Future<bool> send(String input) async {
    final text = input.trim();
    if (state.busy || text.isEmpty) return false;
    if (_requestId != null && _request?.last.text == text) return retry();
    if (text.length > 4000) {
      state = AssistantState(
        messages: state.messages,
        error: 'Tin nhắn tối đa 4.000 ký tự.',
      );
      return false;
    }
    final random = Random.secure(), bytes = List.generate(16, (_) => 0);
    for (var i = 0; i < 16; i++) {
      bytes[i] = random.nextInt(256);
    }
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final id =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    final user = ChatMessage(id, 'user', text);
    final history = [
      for (final message in state.messages)
        message.text.length > 4000
            ? ChatMessage(
                message.id,
                message.role,
                String.fromCharCodes(message.text.runes.take(2000)),
              )
            : message,
    ];
    while (history.length > 14 ||
        history.fold<int>(text.length, (n, m) => n + m.text.length) > 12000) {
      if (history.isEmpty) break;
      history.removeRange(0, min(2, history.length));
    }
    _requestId = id;
    _request = [...history, user];
    return _submit(user);
  }

  Future<bool> retry() async {
    if (state.busy || _requestId == null || _request == null) return false;
    return _submit(_request!.last);
  }

  Future<void> stop() async {
    if (!state.busy) return;
    _generation++;
    final source = _activeStream;
    _activeStream = null;
    if (_cancelRequest?.isCompleted == false) _cancelRequest!.complete();
    _requestId = null;
    _request = null;
    state = AssistantState(
      messages: state.messages,
      pending: state.pending,
      partialReply: state.partialReply,
      stopped: true,
    );
    await source?.cancel();
  }

  Future<bool> _submit(ChatMessage user) async {
    final generation = ++_generation;
    final repository = ref.read(assistantRepositoryProvider);
    final completed = state.messages;
    state = AssistantState(messages: completed, pending: user, busy: true);
    bool current() =>
        ref.mounted &&
        generation == _generation &&
        identical(repository, ref.read(assistantRepositoryProvider));
    try {
      final cancellation = Completer<void>();
      _cancelRequest = cancellation;
      final iterator = StreamIterator(
        repository.stream(
          _requestId!,
          List.unmodifiable(_request!),
          cancelled: cancellation.future,
        ),
      );
      _activeStream = iterator;
      String? reply;
      var partial = '';
      try {
        while (await iterator.moveNext()) {
          if (!current()) return false;
          final update = iterator.current;
          if (update.complete) {
            reply = update.text;
            break;
          }
          partial += update.text;
          state = AssistantState(
            messages: completed,
            pending: user,
            busy: true,
            partialReply: partial,
          );
        }
      } finally {
        await iterator.cancel();
        if (identical(_activeStream, iterator)) _activeStream = null;
      }
      if (!current()) return false;
      if (reply == null) {
        throw const AssistantFailure(
          'Câu trả lời chưa hoàn tất. Bạn có thể kiểm tra lại.',
        );
      }
      final messages = [
        ...completed,
        user,
        ChatMessage('${user.id}-reply', 'assistant', reply),
      ];
      state = AssistantState(
        messages: List.unmodifiable(
          messages.skip(max(0, messages.length - 80)),
        ),
      );
      _requestId = null;
      _request = null;
      return true;
    } catch (error) {
      if (current()) {
        final failure = error is AssistantFailure
            ? error
            : const AssistantFailure(
                'Chưa kết nối được trợ lý. Nội dung của bạn vẫn được giữ.',
              );
        if (failure.terminal) {
          _requestId = null;
          _request = null;
        }
        state = AssistantState(
          messages: completed,
          pending: user,
          partialReply: state.partialReply,
          error: failure.message,
          canRetry: _requestId != null,
        );
      }
      return false;
    }
  }
}
