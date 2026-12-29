import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../core/network/api_exception.dart';
import '../api/sync_api.dart';
import '../db/app_database.dart';
import '../models/sync_models.dart';

class SyncEngine {
  SyncEngine({
    required AppDatabase db,
    required SyncApi api,
    DateTime Function()? clock,
  })  : _db = db,
        _api = api,
        _now = clock ?? DateTime.now;

  final AppDatabase _db;
  final SyncApi _api;
  final DateTime Function() _now;

  final StreamController<String> _notices = StreamController<String>.broadcast();

  Stream<String> get notices => _notices.stream;

  Future<void>? _inFlight;
  bool _rerunRequested = false;

  bool get isRunning => _inFlight != null;

  Future<void> syncNow() {
    final running = _inFlight;
    if (running != null) {
      _rerunRequested = true;
      return running;
    }
    final future = _runLoop();
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
  }

  Future<void> _runLoop() async {
    do {
      _rerunRequested = false;
      await _syncOnce();
    } while (_rerunRequested);
  }

  Future<void> _syncOnce() async {
    await _db.resetSendingMutations();
    await _pushAll();
    await _pullAll();
    await _db.setLastSyncedAt(_now().toUtc());
  }

  Future<void> _pushAll() async {
    while (true) {
      final batch = await _db.pendingBatch(AppConfig.pushBatchSize);
      if (batch.isEmpty) return;

      await _db.markSending(batch.map((m) => m.id).toList(growable: false));
      final mutations = batch.map(_toPushMutation).toList(growable: false);

      List<SyncPushResultItem> results;
      try {
        results = await _api.push(mutations);
      } catch (_) {
        await _db.resetSendingMutations();
        rethrow;
      }

      final byId = {for (final item in results) item.mutationId: item};
      var processedAny = false;

      for (final mutation in batch) {
        final result = byId[mutation.id];
        if (result == null) {
          await _db.markMutationPending(mutation.id);
          continue;
        }
        processedAny = true;
        await _applyPushResult(mutation, result);
      }

      if (!processedAny) return;
    }
  }

  PushMutation _toPushMutation(QueuedMutation mutation) {
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(mutation.payload);
      data = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
    } catch (_) {
      data = <String, dynamic>{};
    }
    return PushMutation(
      mutationId: mutation.id,
      type: mutation.type,
      baseRev: mutation.baseRev,
      data: data,
    );
  }

  Future<void> _applyPushResult(QueuedMutation mutation, SyncPushResultItem result) async {
    switch (result.status) {
      case MutationResultStatus.applied:
        await _completeSuccess(mutation, result);
        break;
      case MutationResultStatus.conflict:
        await _completeSuccess(mutation, result);
        _notices.add(
          'A newer version of your ${mutation.entity} was saved on another device. The server version was kept.',
        );
        break;
      case MutationResultStatus.rejected:
        await _completeRejected(mutation, result);
        break;
    }
  }

  Future<void> _completeSuccess(QueuedMutation mutation, SyncPushResultItem result) async {
    await _db.transaction(() async {
      final queued = await _db.getMutation(mutation.id);
      if (queued == null) return;
      await _db.deleteMutation(mutation.id);

      final record = result.record;
      if (record == null) return;

      final hasNewerPending = await _db.hasOutstandingMutation(
        mutation.entity,
        mutation.entityKey,
        excludeId: mutation.id,
      );
      if (!hasNewerPending) {
        await _db.applyServerRecord(mutation.entity, record);
      }
    });
  }

  Future<void> _completeRejected(QueuedMutation mutation, SyncPushResultItem result) async {
    await _db.transaction(() async {
      final queued = await _db.getMutation(mutation.id);
      if (queued == null) return;
      await _db.deleteMutation(mutation.id);

      final hasNewerPending = await _db.hasOutstandingMutation(
        mutation.entity,
        mutation.entityKey,
        excludeId: mutation.id,
      );
      if (hasNewerPending) return;

      final rollback = queued.rollbackPayload;
      Map<String, dynamic>? previous;
      if (rollback != null) {
        try {
          final decoded = jsonDecode(rollback);
          if (decoded is Map) previous = Map<String, dynamic>.from(decoded);
        } catch (_) {
          previous = null;
        }
      }
      await _db.restoreRollback(
        entity: mutation.entity,
        entityKey: mutation.entityKey,
        previous: previous,
      );
    });

    final message = result.error?.message ?? 'A change could not be saved and was undone.';
    _notices.add(message);
  }

  Future<void> _pullAll() async {
    var cursor = await _db.cursor;
    var fullSnapshot = cursor == null;
    var restartedAfterInvalidCursor = false;
    final seen = <String, Set<String>>{};

    while (true) {
      final SyncPullResult page;
      try {
        page = await _api.pull(cursor: cursor, limit: AppConfig.syncPageSize);
      } on ApiException catch (error) {
        if (error.code == ApiErrorCodes.invalidCursor && !restartedAfterInvalidCursor) {
          restartedAfterInvalidCursor = true;
          cursor = null;
          fullSnapshot = true;
          seen.clear();
          await _db.setMeta(AppDatabase.metaCursor, null);
          continue;
        }
        rethrow;
      }

      if (fullSnapshot) {
        _collectSeen(page.changes, seen);
      }

      await _db.applySyncPage(page.changes, page.cursor);
      cursor = page.cursor;
      if (!page.hasMore) break;
    }

    if (fullSnapshot) {
      await _db.reconcileFullSnapshot(seen);
    }
  }

  void _collectSeen(List<SyncChange> changes, Map<String, Set<String>> seen) {
    for (final change in changes) {
      if (!change.isUpsert) continue;
      final recordId = change.record?['id'];
      seen.putIfAbsent(change.entity, () => <String>{}).add(
            recordId is String ? recordId : change.id,
          );
    }
  }

  Future<void> dispose() => _notices.close();

  @visibleForTesting
  bool get debugRerunRequested => _rerunRequested;
}
