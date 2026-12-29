import 'package:flutter/foundation.dart';

import '../../data/models/auth_models.dart';
import '../config/app_config.dart';
import '../network/api_exception.dart';
import 'token_store.dart';

abstract class TokenRefresher {
  Future<TokenPair> refreshToken(String refreshToken);
}

class SessionManager extends ChangeNotifier {
  SessionManager({
    required TokenStore store,
    required TokenRefresher refresher,
    DateTime Function()? clock,
  })  : _store = store,
        _refresher = refresher,
        _now = clock ?? DateTime.now;

  final TokenStore _store;
  final TokenRefresher _refresher;
  final DateTime Function() _now;

  AuthSession? _session;
  Future<TokenPair>? _refreshInFlight;
  bool _restored = false;

  bool get isRestored => _restored;
  bool get isAuthenticated => _session != null;
  AuthSession? get session => _session;
  AppUser? get user => _session?.user;

  Future<void> restore() async {
    if (_restored) return;
    try {
      _session = AuthSession.tryParse(await _store.read());
    } catch (_) {
      _session = null;
    }
    _restored = true;
    notifyListeners();
  }

  Future<void> save(AuthSession session) async {
    _session = session;
    try {
      await _store.write(session.toJsonString());
    } catch (_) {
    }
    notifyListeners();
  }

  Future<void> clear() async {
    final hadSession = _session != null;
    _session = null;
    try {
      await _store.clear();
    } catch (_) {
    }
    if (hadSession) notifyListeners();
  }

  Future<String?> accessToken({bool forceRefresh = false}) async {
    final current = _session;
    if (current == null) return null;

    final needsRefresh = forceRefresh ||
        !current.accessTokenExpiresAt.isAfter(_now().add(AppConfig.tokenRefreshLeeway));
    if (!needsRefresh) return current.accessToken;

    try {
      await refreshTokens();
      return _session?.accessToken;
    } on ApiException catch (error) {
      if (error.isSessionEnding) return null;
      return current.accessToken;
    } catch (_) {
      return current.accessToken;
    }
  }

  Future<TokenPair> refreshTokens() {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    final current = _session;
    if (current == null) {
      return Future.error(
        ApiException(
          code: ApiErrorCodes.tokenMissing,
          message: 'You are not signed in.',
          statusCode: 401,
        ),
      );
    }

    final future = _performRefresh(current);
    _refreshInFlight = future;
    return future.whenComplete(() {
      if (identical(_refreshInFlight, future)) _refreshInFlight = null;
    });
  }

  Future<TokenPair> _performRefresh(AuthSession current) async {
    try {
      final pair = await _refresher.refreshToken(current.refreshToken);
      final active = _session;
      if (active != null && active.refreshToken == current.refreshToken) {
        final updated = active.copyWithTokens(pair);
        _session = updated;
        try {
          await _store.write(updated.toJsonString());
        } catch (_) {
        }
        notifyListeners();
      }
      return pair;
    } on ApiException catch (error) {
      if (error.isSessionEnding) {
        await clear();
      }
      rethrow;
    }
  }
}
