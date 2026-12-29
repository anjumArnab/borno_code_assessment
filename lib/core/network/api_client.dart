import 'package:dio/dio.dart';

import 'api_exception.dart';

class ApiResult {
  const ApiResult({required this.data, this.meta});

  final dynamic data;
  final Map<String, dynamic>? meta;
}

class ApiClient {
  ApiClient(this._dio);

  final Dio _dio;

  Future<ApiResult> get(String path, {Map<String, dynamic>? query}) {
    return _request(() => _dio.get<dynamic>(path, queryParameters: _clean(query)));
  }

  Future<ApiResult> post(String path, {Object? data, Map<String, dynamic>? query}) {
    return _request(() => _dio.post<dynamic>(path, data: data, queryParameters: _clean(query)));
  }

  Future<ApiResult> put(String path, {Object? data}) {
    return _request(() => _dio.put<dynamic>(path, data: data));
  }

  Future<ApiResult> patch(String path, {Object? data}) {
    return _request(() => _dio.patch<dynamic>(path, data: data));
  }

  Future<ApiResult> delete(String path) {
    return _request(() => _dio.delete<dynamic>(path));
  }

  Future<ApiResult> _request(Future<Response<dynamic>> Function() call) async {
    try {
      final response = await call();
      return _unwrap(response);
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }

  ApiResult _unwrap(Response<dynamic> response) {
    if (response.statusCode == 204) return const ApiResult(data: null);
    final body = response.data;
    if (body is Map) {
      if (body['success'] == true) {
        final meta = body['meta'];
        return ApiResult(
          data: body['data'],
          meta: meta is Map<String, dynamic> ? meta : null,
        );
      }
      throw ApiException.fromEnvelope(body, statusCode: response.statusCode);
    }
    throw ApiException(
      statusCode: response.statusCode,
      code: 'INVALID_RESPONSE',
      message: 'The server returned an unexpected response.',
    );
  }

  Map<String, dynamic>? _clean(Map<String, dynamic>? query) {
    if (query == null) return null;
    query.removeWhere((_, value) => value == null);
    return query.isEmpty ? null : query;
  }
}
