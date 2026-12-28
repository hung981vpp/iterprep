import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_providers.dart';
import '../../features/auth/domain/auth_repository.dart';
import '../config/app_config.dart';

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.code, this.statusCode});
  final String message;
  final String? code;
  final int? statusCode;
  bool get isDefinitiveRejection =>
      statusCode != null &&
      statusCode! >= 400 &&
      statusCode! < 500 &&
      statusCode != 408 &&
      statusCode != 499;
}

final apiUserIdProvider = Provider<String?>((ref) {
  final auth = ref.watch(authRepositoryProvider);
  final session = ref.watch(authSessionProvider);
  return session.asData?.value.account?.id ??
      (session.isLoading ? auth.current.account?.id : null);
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: '${AppConfig.apiBaseUrl.replaceFirst(RegExp(r'/+$'), '')}/',
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
    ),
  );
  ref.onDispose(() => dio.close(force: true));
  return ApiClient(
    dio,
    ref.watch(authRepositoryProvider),
    ref.watch(apiUserIdProvider),
  );
});

/// A client belongs to one signed-in user. Late responses cannot cross accounts.
class ApiClient {
  ApiClient(this._dio, this._auth, this.userId);
  final Dio _dio;
  final AuthRepository _auth;
  final String? userId;

  void _checkUser() {
    if (userId == null || _auth.sessionUserId != userId) {
      throw const ApiFailure(
        'Vui lòng đăng nhập lại để tiếp tục.',
        code: 'session_changed',
      );
    }
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Object? data,
    Map<String, dynamic>? query,
    String? idempotencyKey,
    Duration? receiveTimeout,
  }) async {
    _checkUser();
    try {
      final token = await _auth.accessToken();
      _checkUser();
      if (token == null || token.isEmpty) {
        throw const ApiFailure(
          'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        );
      }
      final result = await _dio.request<dynamic>(
        path,
        data: data,
        queryParameters: query,
        options: Options(
          method: method,
          receiveTimeout: receiveTimeout,
          headers: {
            'Authorization': 'Bearer $token',
            'Idempotency-Key': ?idempotencyKey,
          },
        ),
      );
      _checkUser();
      return result.data;
    } on DioException catch (error) {
      _checkUser();
      final body = error.response?.data;
      final detail = body is Map ? body['detail'] : null;
      final code = detail is Map ? detail['code'] as String? : null;
      final message = switch (error.response?.statusCode) {
        401 => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        403 => 'Tài khoản hiện không có quyền thực hiện thao tác này.',
        404 => 'Khung năng lực này không còn khả dụng. Hãy tải lại danh mục.',
        409 => 'Yêu cầu bị trùng với nội dung khác. Hãy chọn lại mục tiêu.',
        422 => 'Thông tin chưa hợp lệ. Vui lòng kiểm tra lại.',
        _ => 'Chưa kết nối được máy chủ. Vui lòng thử lại.',
      };
      throw ApiFailure(
        message,
        code: code,
        statusCode: error.response?.statusCode,
      );
    } on ApiFailure {
      rethrow;
    } catch (_) {
      throw const ApiFailure(
        'Chưa xác thực được phiên đăng nhập. Vui lòng thử lại.',
      );
    }
  }
}
