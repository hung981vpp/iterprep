class ChatMessage {
  const ChatMessage(this.id, this.role, this.text);
  final String id, role, text;
  Map<String, dynamic> toJson() => {'role': role, 'content': text};
}

class AssistantFailure implements Exception {
  const AssistantFailure(this.message, {this.terminal = false});
  final String message;
  final bool terminal;
}

abstract interface class AssistantRepository {
  Future<String> send(String requestId, List<ChatMessage> messages);
  Stream<ChatUpdate> stream(
    String requestId,
    List<ChatMessage> messages, {
    Future<void>? cancelled,
  });
}

class ChatUpdate {
  const ChatUpdate.delta(this.text) : complete = false;
  const ChatUpdate.complete(this.text) : complete = true;
  final String text;
  final bool complete;
}
