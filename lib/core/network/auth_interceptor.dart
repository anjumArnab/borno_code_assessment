import 'package:dio/dio.dart';

import '../auth/session_manager.dart';
import 'api_exception.dart';

class AuthInterceptor extends Interceptor {
  AuthInterceptor({required SessionManager session, required Dio dio})
      : _session = session,
        _dio = dio;

  final SessionManager _session;
  final Dio _dio;

  static const String _retryExtraKey = '_authRetried';

  static bool isPublicAuthPath(String path) {
    const paths = [
      '/auth/login',
      '/auth/register',
      '/auth/refresh',
      '/auth/forgot-password',
      '/auth/reset-password',
      '/auth/google',
    ];
    return paths.any((p) => path == p || path.endsWith(p));
  }

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (!isPublicAuthPath(options.path)) {
      final token = await _session.accessToken();
      if (token != null) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    final status = err.response?.statusCode;
    final code = _errorCode(err.response?.data);
    final alreadyRetried = options.extra[_retryExtraKey] == true;

    final shouldRefresh = status == 401 &&
        code == ApiErrorCodes.tokenExpired &&
        !alreadyRetried &&
        !isPublicAuthPath(options.path);

    if (!shouldRefresh) {
      handler.next(err);
      return;
    }

    try {
      await _session.refreshTokens();
      final token = _session.session?.accessToken;
      if (token == null) {
        handler.next(err);
        return;
      }
      final retryOptions = options.copyWith(
        headers: {
          ...options.headers,
          'Authorization': 'Bearer $token',
        },
        extra: {
          ...options.extra,
          _retryExtraKey: true,
        },
      );
      final response = await _dio.fetch<dynamic>(retryOptions);
      handler.resolve(response);
    } on DioException catch (retryError) {
      handler.next(retryError);
    } catch (_) {
      handler.next(err);
    }
  }

  static String? _errorCode(dynamic data) {
    if (data is Map) {
      final error = data['error'];
      if (error is Map && error['code'] is String) return error['code'] as String;
    }
    return null;
  }
}
