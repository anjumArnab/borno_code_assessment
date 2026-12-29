import 'package:dio/dio.dart';

import '../../core/auth/session_manager.dart';
import '../../core/config/app_config.dart';
import '../../core/network/api_exception.dart';
import '../models/auth_models.dart';

class AuthApi implements TokenRefresher {
  AuthApi(this._dio);

  final Dio _dio;

  Future<AuthSession> login({
    required String email,
    required String password,
    String deviceName = AppConfig.deviceName,
  }) async {
    final data = await _post('/auth/login', {
      'email': email.trim(),
      'password': password,
      'deviceName': deviceName,
    });
    return AuthSession.fromLoginJson(data);
  }

  @override
  Future<TokenPair> refreshToken(String refreshToken) async {
    final data = await _post('/auth/refresh', {'refreshToken': refreshToken});
    return TokenPair.fromJson(data);
  }

  Future<void> logout(String accessToken) async {
    try {
      await _dio.post<dynamic>(
        '/auth/logout',
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<AppUser> me() async {
    try {
      final response = await _dio.get<dynamic>('/me');
      return AppUser.fromJson(_unwrap(response));
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    try {
      final response = await _dio.post<dynamic>(path, data: body);
      return _unwrap(response);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  Map<String, dynamic> _unwrap(Response<dynamic> response) {
    final data = response.data;
    if (data is Map) {
      if (data['success'] == true && data['data'] is Map) {
        return Map<String, dynamic>.from(data['data'] as Map);
      }
      throw ApiException.fromEnvelope(data, statusCode: response.statusCode);
    }
    throw ApiException(
      statusCode: response.statusCode,
      code: 'INVALID_RESPONSE',
      message: 'The server returned an unexpected response.',
    );
  }
}
