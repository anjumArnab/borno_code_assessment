import 'dart:async';
import 'package:flutter/material.dart';
import 'app.dart';
import 'app_dependencies.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final dependencies = AppDependencies.create();
  unawaited(
    dependencies.bootstrap().catchError((Object error, StackTrace stack) {
      debugPrint('App bootstrap failed: $error');
    }),
  );

  runApp(BornoApp(dependencies: dependencies));
}
