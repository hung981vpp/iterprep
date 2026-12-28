import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_providers.dart';
import '../../features/auth/domain/admin_auth.dart';
import '../config/app_config.dart';

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.code, this.status});
  final String message;
  final String? code;
  final int? status;
}

final accessBlockProvider = NotifierProvider<AccessBlock, ApiFailure?>(
  AccessBlock.new,
);

class AccessBlock extends Notifier<ApiFailure?> {
  @override
  ApiFailure? build() {
    ref.watch(adminUserIdProvider);
    return null;
  }

  void block(ApiFailure failure) => state = failure;
  void clear() => state = null;
}

final adminApiProvider = Provider<AdminApi>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: '${AppConfig.apiBaseUrl.replaceFirst(RegExp(r'/+$'), '')}/',
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(seconds: 20),
    ),
  );
  ref.onDispose(() => dio.close(force: true));
  return AdminApi(
    dio,
    ref.watch(adminAuthProvider),
    ref.watch(adminUserIdProvider),
    onDenied: (failure) {
      if (ref.mounted) ref.read(accessBlockProvider.notifier).block(failure);
    },
  );
});

class AdminApi {
  AdminApi(this.dio, this.auth, this.userId, {this.onDenied});
  final Dio dio;
  final AdminAuth auth;
  final String? userId;
  final void Function(ApiFailure)? onDenied;
  void _identity() {
    if (userId == null || auth.current.userId != userId) {
      throw const ApiFailure(
        'Phiên đăng nhập đã thay đổi. Vui lòng đăng nhập lại.',
        status: 401,
      );
    }
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Object? data,
    Map<String, dynamic>? query,
    String? key,
    String? ifMatch,
  }) async {
    _identity();
    try {
      final token = await auth.accessToken();
      _identity();
      if (token == null || token.isEmpty) {
        throw const ApiFailure('Vui lòng đăng nhập lại.', status: 401);
      }
      final response = await dio.request<dynamic>(
        path,
        data: data,
        queryParameters: query,
        options: Options(
          method: method,
          headers: {
            'Authorization': 'Bearer $token',
            'Idempotency-Key': ?key,
            'If-Match': ?ifMatch,
          },
        ),
      );
      _identity();
      return response.data;
    } on DioException catch (e) {
      _identity();
      final body = e.response?.data;
      final detail = body is Map ? body['detail'] : null;
      final code = detail is Map && detail['code'] is String
          ? detail['code'] as String
          : null;
      final status = e.response?.statusCode;
      final message = switch (code) {
        'provider_auth' => 'API chưa chấp nhận khóa này. Kiểm tra lại API key.',
        'provider_destination_not_allowed' =>
          'Địa chỉ API chưa có trong cấu hình được máy chủ cho phép.',
        'provider_unsupported_capability' => 'API không hỗ trợ lấy danh sách model. Bạn vẫn có thể nhập tên model.',
        'provider_model_unavailable' =>
          'Đã kết nối nhưng không tìm thấy model đã chọn.',
        'provider_timeout' =>
          'API phản hồi quá lâu. Bạn có thể thử lại hoặc nhập tên model.',
        'provider_busy' => 'Đang kiểm tra kết nối khác. Bạn thử lại sau nhé.',
        'provider_tls' || 'provider_tls_policy' || 'provider_dns_rejected' => 'Địa chỉ API chưa đáp ứng yêu cầu kết nối an toàn. Bạn có thể kiểm tra lại địa chỉ.',
        'provider_server' ||
        'provider_request' ||
        'provider_redirect' ||
        'provider_compressed_response' ||
        'provider_protocol' ||
        'provider_response_too_large' ||
        'provider_headers_too_large' => 'API chưa trả được danh sách model. Bạn có thể thử lại hoặc nhập tên model.',
        'provider_rate_limit' =>
          'API đang giới hạn yêu cầu. Bạn thử lại sau nhé.',
        'provider_connection' || 'provider_dns_error' =>
          'Chưa kết nối được API. Kiểm tra địa chỉ hoặc nhập tên model.',
        'provider_invalid_structure' || 'provider_content_type' =>
          'API chưa trả danh sách model phù hợp. Bạn có thể nhập tên model.',
        'invalid_provider_model' => 'Tên model chưa hợp lệ. Nhập đúng tên từ nhà cung cấp, tối đa 200 ký tự và không có khoảng trắng.',
        'setup_worker_unavailable' => 'Máy chủ chưa sẵn sàng kiểm tra và bật AI. Kết nối vẫn được lưu; không cần nhập thêm mã.',
        'revision_conflict' =>
          'Bản nháp đã thay đổi. Tải lại trước khi sửa tiếp.',
        'publication_not_ready' =>
          'Khung chưa đủ điều kiện công bố. Hãy kiểm tra lại.',
        'framework_state_conflict' =>
          'Trạng thái khung đã thay đổi. Hãy tải lại.',
        'content_constraint' => 'Nội dung đang được sử dụng hoặc đã công bố. Cần tạo phiên bản hay mã mới.',
        'content_conflict' =>
          'Mã hoặc phiên bản đã tồn tại. Vui lòng kiểm tra lại.',
        _ => switch (status) {
          401 => 'Phiên đăng nhập không còn hợp lệ. Vui lòng đăng nhập lại.',
          403 =>
            'Tài khoản không có quyền thực hiện thao tác này hoặc đã bị khóa.',
          404 => 'Nội dung không còn tồn tại. Hãy tải lại danh sách.',
          409 => 'Dữ liệu đã thay đổi hoặc yêu cầu bị trùng. Hãy tải lại.',
          422 => 'Thông tin chưa hợp lệ. Hãy kiểm tra các trường đã nhập.',
          _ => 'Chưa kết nối được máy chủ. Vui lòng thử lại.',
        },
      };
      final failure = ApiFailure(message, code: code, status: status);
      if (status == 401 || status == 403) onDenied?.call(failure);
      throw failure;
    } on ApiFailure catch (e) {
      if (auth.current.userId == userId && e.status == 401) onDenied?.call(e);
      rethrow;
    } catch (_) {
      throw const ApiFailure(
        'Chưa xác thực được phiên đăng nhập. Vui lòng thử lại.',
      );
    }
  }
}
