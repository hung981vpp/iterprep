import 'dart:convert';

import '../../../core/network/api_client.dart';
import '../domain/assistant_repository.dart';

class RemoteAssistantRepository implements AssistantRepository {
  RemoteAssistantRepository(this.api);
  final ApiClient api;

  @override
  Stream<ChatUpdate> stream(
    String requestId,
    List<ChatMessage> messages, {
    Future<void>? cancelled,
  }) async* {
    var text = '', frame = '';
    try {
      final bytes = api.stream(
        'assistant/chat/stream',
        idempotencyKey: requestId,
        cancelled: cancelled,
        data: {
          'messages': [for (final message in messages) message.toJson()],
        },
      );
      await for (final line
          in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
        if (line.length + frame.length > 160000) throw const FormatException();
        if (line.isNotEmpty) {
          if (line.startsWith('data:')) {
            frame += '${line.substring(5).trimLeft()}\n';
          }
          continue;
        }
        if (frame.isEmpty) continue;
        final event = jsonDecode(frame);
        frame = '';
        if (event is! Map || event['request_id'] != requestId) {
          throw const FormatException();
        }
        if (event['type'] == 'delta') {
          final delta = event['text'];
          if (delta is! String ||
              delta.isEmpty ||
              text.length + delta.length > 20000) {
            throw const FormatException();
          }
          text += delta;
          yield ChatUpdate.delta(delta);
        } else if (event['type'] == 'done') {
          if (event['status'] == 'PENDING') {
            throw const AssistantFailure(
              'Yêu cầu đang xử lý. Bạn có thể kiểm tra lại sau ít giây.',
            );
          }
          final reply = event['reply'];
          if (event['status'] != 'SUCCEEDED') {
            throw AssistantFailure(
              _streamErrorMessage(event['error_code']),
              terminal: true,
            );
          }
          if (reply is! String ||
              reply.trim().isEmpty ||
              reply.length > 20000 ||
              (text.isNotEmpty && reply != text)) {
            throw const FormatException();
          }
          yield ChatUpdate.complete(reply);
          return;
        } else if (event['type'] == 'error') {
          throw AssistantFailure(_streamErrorMessage(event['code']));
        } else {
          throw const FormatException();
        }
      }
      throw const AssistantFailure(
        'Câu trả lời bị gián đoạn. Bạn có thể kiểm tra lại tin nhắn.',
      );
    } on AssistantFailure {
      rethrow;
    } on ApiFailure catch (error) {
      throw AssistantFailure(
        error.message,
        terminal: error.isDefinitiveRejection,
      );
    } catch (_) {
      throw const AssistantFailure(
        'Phản hồi chưa hợp lệ hoặc bị gián đoạn. Bạn có thể kiểm tra lại.',
      );
    }
  }

  static String _streamErrorMessage(Object? code) => switch (code) {
    'chat_busy' ||
    'chat_rate_limited' => 'Bạn đang gửi hơi nhanh. Hãy chờ một chút nhé.',
    'provider_timeout' =>
      'AI trả lời lâu hơn dự kiến. Bạn có thể kiểm tra lại tin nhắn.',
    'chat_provider_unavailable' ||
    'chat_unavailable' => 'Dịch vụ AI đang gián đoạn. Hãy thử gửi lại sau.',
    'forbidden' => 'Tài khoản hiện không có quyền thực hiện thao tác này.',
    'chat_interrupted' =>
      'Câu trả lời đã bị ngắt. Bạn có thể gửi lại tin nhắn.',
    _ => 'Câu trả lời bị gián đoạn. Bạn có thể kiểm tra lại tin nhắn.',
  };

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
