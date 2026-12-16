import '../../ai_settings/domain/ai_forms.dart';

import 'dart:convert';

import '../../../core/network/admin_api.dart';

class ConsolePage {
  const ConsolePage(this.items, this.next);
  final List<Map<String, dynamic>> items;
  final String? next;
}

class ConsoleOperation {
  ConsoleOperation(this.path, Map<String, dynamic> body)
    : body = Map<String, dynamic>.unmodifiable(
        jsonDecode(jsonEncode(body)) as Map<String, dynamic>,
      );
  final String path;
  final Map<String, dynamic> body;
  final String key = aiUuid();
  int attempts = 0;
}

class ConsoleRepository {
  ConsoleRepository(this.api);
  final AdminApi api;
  ConsoleOperation? pending;
  Future<Map<String, dynamic>>? _flight;
  Future<Map<String, dynamic>> observe(String section) async =>
      Map<String, dynamic>.from(
        await api.request('admin/console/$section') as Map,
      );
  Future<ConsolePage> page(
    String section, {
    String? after,
    String? status,
    String? search,
  }) async {
    final raw = await api.request(
      'admin/console/$section',
      query: {
        'after': ?after,
        'status': ?status,
        if (search != null && search.isNotEmpty) 'search': search,
      },
    ) as Map;
    return ConsolePage([
      for (final r in raw['items'] as List) Map<String, dynamic>.from(r as Map),
    ], raw['next_cursor'] as String?);
  }

  Future<Map<String, dynamic>> detail(String path) async =>
      Map<String, dynamic>.from(await api.request(path) as Map);

  // This repository survives route rebuilds and is replaced on account changes.
  // Uncertain requests retain exact body/key and block a different command.
  Future<Map<String, dynamic>> command(String path, Map<String, dynamic> body) {
    final old = pending;
    if (old != null &&
        (old.path != path || jsonEncode(old.body) != jsonEncode(body))) {
      throw const ApiFailure(
        'Còn thao tác chưa rõ kết quả. Hãy thử lại đúng thao tác trước.',
      );
    }
    final op = pending ??= ConsoleOperation(path, body);
    return _flight ??= _send(op).whenComplete(() => _flight = null);
  }

  Future<Map<String, dynamic>> retry() {
    final op = pending;
    if (op == null) throw const ApiFailure('Không có thao tác đang chờ.');
    return command(op.path, op.body);
  }

  Future<Map<String, dynamic>> _send(ConsoleOperation op) async {
    if (op.attempts >= 3) {
      throw const ApiFailure(
        'Đã dùng đủ 3 lượt gửi. Kiểm tra trạng thái máy chủ trước khi thao tác tiếp.',
      );
    }
    op.attempts++;
    try {
      final result = await api.request(
        op.path,
        method: 'POST',
        data: op.body,
        key: op.key,
      ) as Map;
      if (identical(pending, op)) pending = null;
      return Map<String, dynamic>.from(result);
    } on ApiFailure catch (e) {
      if (e.status != null &&
          e.status! >= 400 &&
          e.status! < 500 &&
          e.status != 408 &&
          e.status != 429) {
        if (identical(pending, op)) pending = null;
      }
      rethrow;
    }
  }
}
