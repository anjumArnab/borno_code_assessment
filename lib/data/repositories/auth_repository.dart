import 'dart:async';

import '../../core/auth/session_manager.dart';
import '../api/auth_api.dart';
import '../db/app_database.dart';

class AuthRepository {
  AuthRepository({
    required AuthApi api,
    required SessionManager session,
    required AppDatabase db,
  })  : _api = api,
        _session = session,
        _db = db {
    _wasAuthenticated = _session.isAuthenticated;
    _session.addListener(_onSessionChanged);
  }

  final AuthApi _api;
  final SessionManager _session;
  final AppDatabase _db;

  bool _wasAuthenticated = false;
  bool _explicitLogout = false;

  void _onSessionChanged() {
    final isAuthenticated = _session.isAuthenticated;
    if (_wasAuthenticated && !isAuthenticated && !_explicitLogout) {
      unawaited(_wipeLocalData());
    }
    _wasAuthenticated = isAuthenticated;
  }

  Future<void> restore() => _session.restore();

  Future<void> login({required String email, required String password}) async {
    final result = await _api.login(email: email, password: password);

    final cachedUserId = await _db.getMeta(AppDatabase.metaCurrentUserId);
    if (cachedUserId != null && cachedUserId != result.user.id) {
      await _db.clearAllUserData();
    }
    await _db.setMeta(AppDatabase.metaCurrentUserId, result.user.id);
    await _session.save(result);
  }

  Future<void> logout() async {
    _explicitLogout = true;
    try {
      final token = _session.session?.accessToken;
      if (token != null) {
        try {
          await _api.logout(token);
        } catch (_) {
        }
      }
      await _session.clear();
      await _wipeLocalData();
    } finally {
      _explicitLogout = false;
    }
  }

  Future<void> _wipeLocalData() async {
    try {
      await _db.clearAllUserData();
    } catch (_) {
    }
  }
}
