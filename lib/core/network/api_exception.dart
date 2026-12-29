import 'package:dio/dio.dart';

class ApiFieldError {
  const ApiFieldError({required this.field, required this.message});

  final String field;
  final String message;

  static ApiFieldError? tryParse(dynamic json) {
    if (json is! Map) return null;
    final field = json['field'];
    final message = json['message'];
    if (field is! String || message is! String) return null;
    return ApiFieldError(field: field, message: message);
  }
}

class ApiErrorCodes {
  ApiErrorCodes._();

  static const String invalidJson = 'INVALID_JSON';
  static const String uploadError = 'UPLOAD_ERROR';
  static const String invalidCursor = 'INVALID_CURSOR';
  static const String tokenExpired = 'TOKEN_EXPIRED';
  static const String tokenMissing = 'TOKEN_MISSING';
  static const String tokenInvalid = 'TOKEN_INVALID';
  static const String sessionRevoked = 'SESSION_REVOKED';
  static const String refreshTokenInvalid = 'REFRESH_TOKEN_INVALID';
  static const String refreshTokenReused = 'REFRESH_TOKEN_REUSED';
  static const String invalidCredentials = 'INVALID_CREDENTIALS';
  static const String mediaUrlExpired = 'MEDIA_URL_EXPIRED';
  static const String googleTokenInvalid = 'GOOGLE_TOKEN_INVALID';
  static const String paymentRequired = 'PAYMENT_REQUIRED';
  static const String forbidden = 'FORBIDDEN';
  static const String notEnrolled = 'NOT_ENROLLED';
  static const String accountDisabled = 'ACCOUNT_DISABLED';
  static const String notFound = 'NOT_FOUND';
  static const String revisionConflict = 'REVISION_CONFLICT';
  static const String emailTaken = 'EMAIL_TAKEN';
  static const String rateLimited = 'RATE_LIMITED';
  static const String internalError = 'INTERNAL_ERROR';
  static const String paymentGatewayError = 'PAYMENT_GATEWAY_ERROR';
  static const String featureNotConfigured = 'FEATURE_NOT_CONFIGURED';

  static const Set<String> sessionEnding = {
    tokenMissing,
    tokenInvalid,
    sessionRevoked,
    refreshTokenInvalid,
    refreshTokenReused,
    accountDisabled,
  };
}

class ApiException implements Exception {
  ApiException({
    required this.message,
    this.statusCode,
    this.code = 'UNKNOWN',
    this.details,
    this.requestId,
    this.retryAfter,
    this.isNetwork = false,
  });

  factory ApiException.network(String message) =>
      ApiException(message: message, code: 'NETWORK_ERROR', isNetwork: true);

  factory ApiException.cancelled() =>
      ApiException(message: 'Request cancelled', code: 'CANCELLED', isNetwork: true);

  final String message;
  final int? statusCode;
  final String code;
  final List<ApiFieldError>? details;
  final String? requestId;
  final Duration? retryAfter;
  final bool isNetwork;

  bool get isSessionEnding => ApiErrorCodes.sessionEnding.contains(code);

  factory ApiException.fromEnvelope(
    Map<dynamic, dynamic> envelope, {
    int? statusCode,
    Duration? retryAfter,
  }) {
    final error = envelope['error'];
    if (error is Map) {
      final rawDetails = error['details'];
      final details = <ApiFieldError>[];
      if (rawDetails is List) {
        for (final item in rawDetails) {
          final parsed = ApiFieldError.tryParse(item);
          if (parsed != null) details.add(parsed);
        }
      }
      final requestId = error['requestId'];
      return ApiException(
        statusCode: statusCode,
        code: (error['code'] as String?) ?? 'UNKNOWN',
        message: (error['message'] as String?) ?? 'Something went wrong.',
        details: details.isEmpty ? null : List.unmodifiable(details),
        requestId: requestId is String ? requestId : null,
        retryAfter: retryAfter,
      );
    }
    return ApiException(
      statusCode: statusCode,
      code: 'UNKNOWN',
      message: 'Something went wrong.',
      retryAfter: retryAfter,
    );
  }

  factory ApiException.fromDio(DioException error) {
    final response = error.response;
    final retryAfter = _parseRetryAfter(response?.headers.value('retry-after'));

    if (response != null) {
      final data = response.data;
      if (data is Map) {
        return ApiException.fromEnvelope(
          data,
          statusCode: response.statusCode,
          retryAfter: retryAfter,
        );
      }
      return ApiException(
        statusCode: response.statusCode,
        code: 'HTTP_${response.statusCode ?? 0}',
        message: _messageForStatus(response.statusCode),
        retryAfter: retryAfter,
      );
    }

    switch (error.type) {
      case DioExceptionType.cancel:
        return ApiException.cancelled();
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return ApiException.network('The connection timed out. Check your internet and try again.');
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
      default:
        return ApiException.network('Could not reach the server. Check your internet connection.');
    }
  }

  static Duration? _parseRetryAfter(String? value) {
    if (value == null) return null;
    final seconds = int.tryParse(value.trim());
    if (seconds == null) return null;
    return Duration(seconds: seconds.clamp(0, 3600));
  }

  static String _messageForStatus(int? status) {
    switch (status) {
      case 401:
        return 'Please sign in again.';
      case 403:
        return 'You do not have access to this action.';
      case 404:
        return 'The requested item was not found.';
      case 429:
        return 'Too many requests. Please wait a moment and try again.';
      case 500:
      case 502:
        return 'The server had a problem. Please try again.';
      case 503:
        return 'This feature is not available right now.';
      default:
        return 'Something went wrong. Please try again.';
    }
  }

  @override
  String toString() => 'ApiException($code, status: $statusCode, network: $isNetwork, message: $message)';
}

String friendlyApiMessage(ApiException error) {
  if (error.details != null && error.details!.isNotEmpty) {
    return error.details!.map((d) => d.message).join('\n');
  }
  if (error.code == ApiErrorCodes.invalidCredentials) {
    return 'Incorrect email or password.';
  }
  return error.message;
}
