import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/auth/session_manager.dart';
import '../../core/connectivity/connectivity_monitor.dart';
import '../../core/network/api_exception.dart';
import '../../core/socket/socket_service.dart';
import '../db/app_database.dart';
import 'sync_engine.dart';
import 'sync_scheduler.dart';

class SyncController extends ChangeNotifier implements SyncScheduler {
  SyncController({
    required AppDatabase db,
    required SessionManager session,
    required SyncEngine engine,
    required SocketService socket,
    required ConnectivityMonitor connectivity,
    DateTime Function()? clock,
  })  : _db = db,
        _session = session,
        _engine = engine,
        _socket = socket,
        _connectivity = connectivity,
        _now = clock ?? DateTime.now {
    _socket.onSyncChanged = (_) => scheduleSync();
    _socket.onAuthenticated = () => scheduleSync(delay: Duration.zero);
    _socket.onSessionRevoked = _onSessionRevoked;
    _session.addListener(_onSessionChanged);
  }

  final AppDatabase _db;
  final SessionManager _session;
  final SyncEngine _engine;
  final SocketService _socket;
  final ConnectivityMonitor _connectivity;
  final DateTime Function() _now;

  StreamSubscription<bool>? _connectivitySub;
  StreamSubscription<int>? _pendingSub;
  Timer? _debounceTimer;
  Timer? _retryTimer;

  bool _initialized = false;
  bool _started = false;
  bool _online = true;
  bool _syncing = false;
  int _pendingCount = 0;
  int _retryAttempt = 0;
  DateTime? _lastSyncedAt;
  String? _lastError;

  Stream<String> get notices => _engine.notices;

  bool get isOnline => _online;
  bool get isSyncing => _syncing;
  int get pendingCount => _pendingCount;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get lastError => _lastError;
  bool get isRealtimeConnected => _socket.isAuthenticated;
  bool get hasStarted => _started;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _online = await _connectivity.checkOnline();
    _connectivitySub = _connectivity.onOnlineChanged.listen(_onConnectivityChanged);
    _pendingSub = _db.watchPendingCount().listen((count) {
      if (_pendingCount == count) return;
      _pendingCount = count;
      notifyListeners();
    });
    if (_session.isAuthenticated) {
      _startSession();
    }
  }

  void _onSessionChanged() {
    if (_session.isAuthenticated && !_started) {
      _startSession();
    } else if (!_session.isAuthenticated && _started) {
      _stopSession();
    }
  }

  void _onSessionRevoked() {
    unawaited(_session.clear());
  }

  void _startSession() {
    _started = true;
    _retryAttempt = 0;
    _lastError = null;
    _syncing = false;
    _lastSyncedAt = null;
    _socket.start();
    notifyListeners();
    unawaited(_loadLastSyncedAt());
    scheduleSync(delay: Duration.zero);
  }

  Future<void> _loadLastSyncedAt() async {
    try {
      final value = await _db.lastSyncedAt;
      if (!_started) return;
      _lastSyncedAt = value;
      notifyListeners();
    } catch (_) {
    }
  }

  void _stopSession() {
    _started = false;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryAttempt = 0;
    _socket.stop();
    _syncing = false;
    _pendingCount = 0;
    _lastSyncedAt = null;
    _lastError = null;
    notifyListeners();
  }

  void _onConnectivityChanged(bool online) {
    if (_online == online) return;
    _online = online;
    if (online) {
      _retryAttempt = 0;
      _retryTimer?.cancel();
      _retryTimer = null;
      _socket.ensureConnected();
      scheduleSync(delay: Duration.zero);
    } else {
      _retryTimer?.cancel();
      _retryTimer = null;
    }
    notifyListeners();
  }

  @override
  void scheduleSync({Duration? delay}) {
    if (!_session.isAuthenticated || !_started) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(delay ?? AppConfig.syncDebounce, () {
      _debounceTimer = null;
      unawaited(_runSync());
    });
  }

  Future<void> syncNow() => _runSync();

  Future<void> onAppResumed() async {
    if (!_session.isAuthenticated) return;
    _socket.ensureConnected();
    final online = await _connectivity.checkOnline();
    if (online != _online) {
      _onConnectivityChanged(online);
      return;
    }
    if (online) scheduleSync(delay: Duration.zero);
  }

  Future<void> _runSync() async {
    if (!_session.isAuthenticated || !_started) return;
    if (!_online) {
      notifyListeners();
      return;
    }
    if (_syncing) {
      unawaited(_engine.syncNow().catchError((Object _) {}));
      return;
    }

    _syncing = true;
    _lastError = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    notifyListeners();

    try {
      await _engine.syncNow();
      _retryAttempt = 0;
      _lastSyncedAt = _now();
      _lastError = null;
    } on ApiException catch (error) {
      if (error.isNetwork) {
        _lastError = 'Can\'t reach the server. Retrying when the connection is back.';
      } else if (error.code == ApiErrorCodes.rateLimited) {
        _lastError = 'The server is busy. Retrying shortly.';
      } else if (error.isSessionEnding) {
        _lastError = null;
      } else {
        _lastError = friendlyApiMessage(error);
        _scheduleRetry(error.retryAfter);
      }
      if (error.isNetwork) _scheduleRetry(null);
    } catch (error) {
      debugPrint('Sync failed: $error');
      _lastError = 'Sync failed. Retrying shortly.';
      _scheduleRetry(null);
    } finally {
      if (_started) {
        _syncing = false;
        notifyListeners();
      }
    }
  }

  void _scheduleRetry(Duration? retryAfter) {
    if (!_started || !_session.isAuthenticated) return;
    _retryTimer?.cancel();
    final Duration delay;
    if (retryAfter != null) {
      delay = retryAfter;
    } else {
      final exponent = _retryAttempt.clamp(0, 5);
      final seconds = (1 << exponent).clamp(2, 60);
      delay = Duration(seconds: seconds);
      _retryAttempt++;
    }
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (_online) unawaited(_runSync());
    });
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    _connectivitySub?.cancel();
    _pendingSub?.cancel();
    _debounceTimer?.cancel();
    _retryTimer?.cancel();
    _socket.stop();
    super.dispose();
  }
}
