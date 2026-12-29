import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../auth/session_manager.dart';

class SocketService {
  SocketService({
    required String wsUrl,
    required SessionManager session,
    @visibleForTesting WebSocketChannel Function(Uri uri)? channelFactory,
  })  : _wsUrl = wsUrl,
        _session = session,
        _channelFactory = channelFactory ?? WebSocketChannel.connect;

  final String _wsUrl;
  final SessionManager _session;
  final WebSocketChannel Function(Uri uri) _channelFactory;

  void Function(String? entity)? onSyncChanged;

  void Function()? onAuthenticated;

  void Function()? onSessionRevoked;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  Timer? _authTimeoutTimer;
  Timer? _reauthTimer;

  bool _shouldRun = false;
  bool _connecting = false;
  bool _authenticated = false;
  bool _disposed = false;
  int _generation = 0;
  int _reconnectAttempt = 0;

  bool get isAuthenticated => _authenticated;
  bool get isRunning => _shouldRun;

  void start() {
    if (_disposed) return;
    if (_shouldRun) {
      ensureConnected();
      return;
    }
    _shouldRun = true;
    _reconnectAttempt = 0;
    unawaited(_connect());
  }

  void stop() {
    _shouldRun = false;
    _generation++;
    _cancelTimers();
    _teardownChannel();
    _connecting = false;
    _authenticated = false;
  }

  void ensureConnected() {
    if (!_shouldRun || _channel != null || _connecting) return;
    if (_reconnectTimer != null) return;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    if (!_shouldRun || _connecting || _channel != null || _disposed) return;
    if (!_session.isAuthenticated) return;

    _connecting = true;
    final generation = ++_generation;
    final WebSocketChannel channel;
    try {
      final token = await _session.accessToken();
      if (!_shouldRun || generation != _generation) return;
      if (token == null) {
        _connecting = false;
        if (!_session.isAuthenticated) stop();
        return;
      }

      channel = _channelFactory(Uri.parse(_wsUrl));
      _channel = channel;
      _authenticated = false;

      _subscription = channel.stream.listen(
        (raw) => _onFrame(raw, generation),
        onError: (Object _) => _onDisconnected(generation),
        onDone: () => _onDisconnected(generation),
        cancelOnError: false,
      );

      unawaited(
        channel.ready.then((_) {
          if (!_shouldRun || generation != _generation) {
            _closeQuietly(channel);
            return;
          }
          _connecting = false;
          _send({'type': 'auth', 'data': {'token': token}});
          _authTimeoutTimer?.cancel();
          _authTimeoutTimer = Timer(const Duration(seconds: 10), () {
            if (generation == _generation && !_authenticated) {
              _forceReconnect(generation);
            }
          });
        }).catchError((Object _) {
          if (generation == _generation) _onDisconnected(generation);
        }),
      );
    } catch (_) {
      if (generation == _generation) {
        _connecting = false;
        _onDisconnected(generation);
      }
    }
  }

  void _onFrame(dynamic raw, int generation) {
    if (generation != _generation || raw is! String) return;
    Map<String, dynamic> frame;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      frame = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }

    final type = frame['type'];
    final data = frame['data'];
    switch (type) {
      case 'auth.ok':
        _authenticated = true;
        _reconnectAttempt = 0;
        _authTimeoutTimer?.cancel();
        _startPing();
        _scheduleReauth(data is Map ? data['expiresAt'] : null);
        onAuthenticated?.call();
        break;
      case 'sync.changed':
        if (data is Map) {
          final entity = data['entity'];
          onSyncChanged?.call(entity is String ? entity : null);
        } else {
          onSyncChanged?.call(null);
        }
        break;
      case 'error':
        debugPrint('WebSocket error frame: $data');
        break;
      case 'pong':
      default:
        break;
    }
  }

  void _startPing() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      _send({'type': 'ping'});
    });
  }

  void _scheduleReauth(dynamic expiresAtRaw) {
    _reauthTimer?.cancel();
    DateTime? expiresAt;
    if (expiresAtRaw is String) expiresAt = DateTime.tryParse(expiresAtRaw);
    expiresAt ??= DateTime.now().add(const Duration(minutes: 10));

    var delay = expiresAt.difference(DateTime.now()) - const Duration(seconds: 30);
    if (delay < const Duration(seconds: 5)) delay = const Duration(seconds: 5);

    _reauthTimer = Timer(delay, () async {
      if (!_shouldRun || !_authenticated) return;
      final token = await _session.accessToken(forceRefresh: true);
      if (!_shouldRun) return;
      if (token != null && _authenticated) {
        _send({'type': 'auth', 'data': {'token': token}});
      } else if (!_session.isAuthenticated) {
        stop();
      }
    });
  }

  void _send(Map<String, dynamic> frame) {
    try {
      _channel?.sink.add(jsonEncode(frame));
    } catch (_) {
    }
  }

  void _forceReconnect(int generation) {
    if (generation != _generation) return;
    _generation++;
    _cancelTimers();
    _teardownChannel();
    _connecting = false;
    _authenticated = false;
    if (!_shouldRun) return;
    _scheduleReconnect();
  }

  void _onDisconnected(int generation) {
    if (generation != _generation) return;
    final closeCode = _channel?.closeCode;
    _generation++;
    _cancelTimers();
    _teardownChannel();
    _connecting = false;
    _authenticated = false;

    if (!_shouldRun || _disposed) return;

    if (closeCode == 4403) {
      _shouldRun = false;
      onSessionRevoked?.call();
      unawaited(_session.clear());
      return;
    }

    if (closeCode == 4401) {
      unawaited(_handleExpiredAuth());
      return;
    }

    _scheduleReconnect();
  }

  Future<void> _handleExpiredAuth() async {
    await _session.accessToken(forceRefresh: true);
    if (!_shouldRun || _disposed || !_session.isAuthenticated) {
      if (!_session.isAuthenticated) _shouldRun = false;
      return;
    }
    _scheduleReconnect(immediate: true);
  }

  void _scheduleReconnect({bool immediate = false}) {
    if (!_shouldRun || _disposed) return;
    _reconnectTimer?.cancel();
    final Duration delay;
    if (immediate) {
      delay = const Duration(milliseconds: 250);
    } else {
      final exponent = _reconnectAttempt.clamp(0, 5);
      final baseSeconds = 1 << exponent;
      final jitter = Random().nextInt(400);
      delay = Duration(seconds: baseSeconds, milliseconds: jitter);
      _reconnectAttempt++;
    }
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      unawaited(_connect());
    });
  }

  void _cancelTimers() {
    _pingTimer?.cancel();
    _pingTimer = null;
    _authTimeoutTimer?.cancel();
    _authTimeoutTimer = null;
    _reauthTimer?.cancel();
    _reauthTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _teardownChannel() {
    _subscription?.cancel();
    _subscription = null;
    final channel = _channel;
    _channel = null;
    if (channel != null) _closeQuietly(channel);
  }

  void _closeQuietly(WebSocketChannel channel) {
    try {
      unawaited(channel.sink.close(1000).catchError((Object _) {}));
    } catch (_) {
    }
  }

  void dispose() {
    _disposed = true;
    stop();
  }
}
