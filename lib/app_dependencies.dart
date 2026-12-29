import 'package:dio/dio.dart';

import 'core/auth/session_manager.dart';
import 'core/auth/token_store.dart';
import 'core/config/app_config.dart';
import 'core/connectivity/connectivity_monitor.dart';
import 'core/network/api_client.dart';
import 'core/network/auth_interceptor.dart';
import 'core/socket/socket_service.dart';
import 'data/api/auth_api.dart';
import 'data/api/sync_api.dart';
import 'data/db/app_database.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/bookmark_repository.dart';
import 'data/repositories/course_repository.dart';
import 'data/repositories/lesson_repository.dart';
import 'data/repositories/note_repository.dart';
import 'data/repositories/progress_repository.dart';
import 'data/sync/sync_controller.dart';
import 'data/sync/sync_engine.dart';
import 'features/auth/auth_controller.dart';

class AppDependencies {
  AppDependencies({
    required this.database,
    required this.session,
    required this.socket,
    required this.connectivity,
    required this.syncEngine,
    required this.syncController,
    required this.authRepository,
    required this.authController,
    required this.courseRepository,
    required this.lessonRepository,
    required this.progressRepository,
    required this.noteRepository,
    required this.bookmarkRepository,
  });

  factory AppDependencies.create() {
    final database = AppDatabase();

    final baseOptions = BaseOptions(
      baseUrl: AppConfig.apiBaseUrl,
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: AppConfig.receiveTimeout,
      sendTimeout: AppConfig.sendTimeout,
      headers: const {'Accept': 'application/json'},
    );

    final authApi = AuthApi(Dio(baseOptions));
    final session = SessionManager(
      store: SecureTokenStore(),
      refresher: authApi,
    );

    final apiDio = Dio(baseOptions);
    apiDio.interceptors.add(AuthInterceptor(session: session, dio: apiDio));
    final client = ApiClient(apiDio);

    final syncEngine = SyncEngine(db: database, api: SyncApi(client));
    final socket = SocketService(wsUrl: AppConfig.wsUrl, session: session);
    final connectivity = ConnectivityPlusMonitor();
    final syncController = SyncController(
      db: database,
      session: session,
      engine: syncEngine,
      socket: socket,
      connectivity: connectivity,
    );

    final authRepository = AuthRepository(
      api: authApi,
      session: session,
      db: database,
    );
    final authController = AuthController(
      repository: authRepository,
      session: session,
    );

    return AppDependencies(
      database: database,
      session: session,
      socket: socket,
      connectivity: connectivity,
      syncEngine: syncEngine,
      syncController: syncController,
      authRepository: authRepository,
      authController: authController,
      courseRepository: CourseRepository(db: database, scheduler: syncController),
      lessonRepository: LessonRepository(db: database),
      progressRepository: ProgressRepository(db: database, scheduler: syncController),
      noteRepository: NoteRepository(db: database, scheduler: syncController),
      bookmarkRepository: BookmarkRepository(db: database, scheduler: syncController),
    );
  }

  final AppDatabase database;
  final SessionManager session;
  final SocketService socket;
  final ConnectivityMonitor connectivity;
  final SyncEngine syncEngine;
  final SyncController syncController;
  final AuthRepository authRepository;
  final AuthController authController;
  final CourseRepository courseRepository;
  final LessonRepository lessonRepository;
  final ProgressRepository progressRepository;
  final NoteRepository noteRepository;
  final BookmarkRepository bookmarkRepository;

  Future<void> bootstrap() async {
    await authController.bootstrap();
    await syncController.init();
  }
}
