import 'package:flutter/foundation.dart';

import '../../core/auth/session_manager.dart';
import '../../core/network/api_exception.dart';
import '../../data/models/auth_models.dart';
import '../../data/repositories/auth_repository.dart';

enum AuthStatus { booting, authenticated, unauthenticated }

class AuthController extends ChangeNotifier {
  AuthController({
    required AuthRepository repository,
    required SessionManager session,
  })  : _repository = repository,
        _session = session {
    _session.addListener(_onSessionChanged);
  }

  final AuthRepository _repository;
  final SessionManager _session;

  bool _submitting = false;
  String? _errorMessage;

  AuthStatus get status {
    if (!_session.isRestored) return AuthStatus.booting;
    return _session.isAuthenticated ? AuthStatus.authenticated : AuthStatus.unauthenticated;
  }

  AppUser? get user => _session.user;
  bool get isSubmitting => _submitting;
  String? get errorMessage => _errorMessage;

  Future<void> bootstrap() async {
    await _repository.restore();
  }

  void _onSessionChanged() {
    if (!_session.isAuthenticated) {
      _errorMessage = null;
    }
    notifyListeners();
  }

  Future<bool> login({required String email, required String password}) async {
    if (_submitting) return false;
    _submitting = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _repository.login(email: email, password: password);
      return true;
    } on ApiException catch (error) {
      _errorMessage = error.isNetwork
          ? 'You need an internet connection to sign in. Once signed in, your courses work offline.'
          : friendlyApiMessage(error);
      return false;
    } catch (_) {
      _errorMessage = 'Something went wrong while signing in. Please try again.';
      return false;
    } finally {
      _submitting = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    _submitting = true;
    notifyListeners();
    try {
      await _repository.logout();
    } finally {
      _submitting = false;
      _errorMessage = null;
      notifyListeners();
    }
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    super.dispose();
  }
}
