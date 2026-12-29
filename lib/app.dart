import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app_dependencies.dart';
import 'core/auth/session_manager.dart';
import 'core/theme/app_theme.dart';
import 'data/db/app_database.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/bookmark_repository.dart';
import 'data/repositories/course_repository.dart';
import 'data/repositories/lesson_repository.dart';
import 'data/repositories/note_repository.dart';
import 'data/repositories/progress_repository.dart';
import 'data/sync/sync_controller.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_page.dart';
import 'features/dashboard/app_dashboard.dart';

class BornoApp extends StatelessWidget {
  const BornoApp({super.key, required this.dependencies});

  final AppDependencies dependencies;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppDatabase>.value(value: dependencies.database),
        ChangeNotifierProvider<SessionManager>.value(value: dependencies.session),
        ChangeNotifierProvider<AuthController>.value(value: dependencies.authController),
        ChangeNotifierProvider<SyncController>.value(value: dependencies.syncController),
        Provider<AuthRepository>.value(value: dependencies.authRepository),
        Provider<CourseRepository>.value(value: dependencies.courseRepository),
        Provider<LessonRepository>.value(value: dependencies.lessonRepository),
        Provider<ProgressRepository>.value(value: dependencies.progressRepository),
        Provider<NoteRepository>.value(value: dependencies.noteRepository),
        Provider<BookmarkRepository>.value(value: dependencies.bookmarkRepository),
      ],
      child: MaterialApp(
        title: 'Borno Learn',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.system,
        home: const _RootGate(),
      ),
    );
  }
}

class _RootGate extends StatelessWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context) {
    final status = context.select<AuthController, AuthStatus>((auth) => auth.status);

    return switch (status) {
      AuthStatus.booting => const _SplashScreen(),
      AuthStatus.authenticated => const AppDashboard(),
      AuthStatus.unauthenticated => const LoginPage(),
    };
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [scheme.primary, scheme.tertiary],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(Icons.school_rounded, color: scheme.onPrimary, size: 36),
            ),
            const SizedBox(height: 18),
            Text(
              'Borno Learn',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 18),
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          ],
        ),
      ),
    );
  }
}
