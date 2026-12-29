class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = 'https://jobs-task-api.bornocode.com/api/v1';
  static const String wsUrl = 'wss://jobs-task-api.bornocode.com/ws';

  static const String deviceName = 'Borno Learn Mobile';

  static const int syncPageSize = 200;

  static const int pushBatchSize = 50;

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 30);
  static const Duration sendTimeout = Duration(seconds: 30);

  static const Duration tokenRefreshLeeway = Duration(seconds: 30);

  static const Duration syncDebounce = Duration(milliseconds: 350);
}
