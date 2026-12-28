import '../../../core/network/api_client.dart';
import '../domain/assistant_repository.dart';

class RemoteAssistantRepository implements AssistantRepository {
  RemoteAssistantRepository(this.api);
  final ApiClient api;

  @override
  Future<String> send(String requestId, List<ChatMessage> messages) async {
    try {
      final data = await api.request(
        'assistant/chat',
        method: 'POST',
        idempotencyKey: requestId,
        receiveTimeout: const Duration(seconds: 65),
        data: {
          'messages': [for (final message in messages) message.toJson()],
        },
      );
      if (data is! Map || data['request_id'] != requestId) {
        throw const AssistantFailure(
          'Phản hồi chưa hợp lệ. Hãy kiểm tra lại yêu cầu.',
        );
      }
      if (data['status'] == 'SUCCEEDED' &&
          data['reply'] is String &&
          (data['reply'] as String).trim().isNotEmpty &&
          (data['reply'] as String).length <= 20000) {
        return data['reply'] as String;
      }
      if (data['status'] == 'PENDING') {
        throw const AssistantFailure(
          'Yêu cầu đang được xử lý. Bạn có thể kiểm tra lại sau ít giây.',
        );
      }
      throw const AssistantFailure(
        'Chưa nhận được câu trả lời. Bạn có thể gửi lại tin nhắn.',
        terminal: true,
      );
    } on ApiFailure catch (error) {
      throw AssistantFailure(
        switch (error.code) {
          'chat_unavailable' =>
            'Trợ lý đang tạm gián đoạn. Vui lòng thử lại sau.',
          'chat_busy' || 'chat_rate_limited' =>
            'Bạn đang gửi hơi nhanh. Hãy chờ một chút nhé.',
          'provider_timeout' =>
            'AI trả lời lâu hơn dự kiến. Nội dung của bạn vẫn được giữ.',
          'chat_request_conflict' =>
            'Yêu cầu đã thay đổi. Vui lòng gửi lại tin nhắn.',
          _ =>
            error.statusCode == 401 || error.statusCode == 403
                ? error.message
                : 'Chưa nhận được câu trả lời. Hãy kiểm tra lại yêu cầu.',
        },
        terminal:
            error.code != null &&
            error.statusCode != null &&
            error.statusCode! >= 400,
      );
    }
  }
}
