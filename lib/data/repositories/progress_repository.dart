import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';
import '../sync/sync_scheduler.dart';

class ProgressRepository {
  ProgressRepository({
    required AppDatabase db,
    required SyncScheduler scheduler,
    Uuid? uuid,
  })  : _db = db,
        _scheduler = scheduler,
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final SyncScheduler _scheduler;
  final Uuid _uuid;

  Stream<ProgressRow?> watchForLesson(String lessonId) {
    return (_db.select(_db.progressEntries)..where((t) => t.lessonId.equals(lessonId)))
        .watchSingleOrNull();
  }

  Future<ProgressRow?> forLesson(String lessonId) {
    return (_db.select(_db.progressEntries)..where((t) => t.lessonId.equals(lessonId)))
        .getSingleOrNull();
  }

  Future<void> saveProgress({
    required String lessonId,
    required int positionSeconds,
    required bool completed,
  }) async {
    final now = DateTime.now().toUtc();
    final position = positionSeconds < 0 ? 0 : positionSeconds;
    final status = completed ? 'completed' : 'in_progress';

    await _db.transaction(() async {
      final existing =
          await (_db.select(_db.progressEntries)..where((t) => t.lessonId.equals(lessonId)))
              .getSingleOrNull();

      if (existing == null) {
        await _db.into(_db.progressEntries).insert(
              ProgressRow(
                id: _uuid.v4(),
                lessonId: lessonId,
                positionSeconds: position,
                status: status,
                rev: 0,
                clientUpdatedAt: now,
                updatedAt: now,
              ),
            );
        await _db.enqueueMutation(
          mutationId: _uuid.v4(),
          type: 'progress.upsert',
          entity: 'progress',
          entityKey: lessonId,
          data: {
            'lessonId': lessonId,
            'positionSeconds': position,
            'completed': completed,
            'clientUpdatedAt': now.toIso8601String(),
          },
          rollback: null,
          coalesce: true,
        );
      } else {
        await (_db.update(_db.progressEntries)..where((t) => t.id.equals(existing.id))).write(
          ProgressEntriesCompanion(
            positionSeconds: Value(position),
            status: Value(status),
            clientUpdatedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
        await _db.enqueueMutation(
          mutationId: _uuid.v4(),
          type: 'progress.upsert',
          entity: 'progress',
          entityKey: lessonId,
          data: {
            'lessonId': lessonId,
            'positionSeconds': position,
            'completed': completed,
            'clientUpdatedAt': now.toIso8601String(),
          },
          rollback: progressRowToApiJson(existing),
          coalesce: true,
        );
      }
    });

    _scheduler.scheduleSync();
  }

  Future<void> setCompleted({
    required String lessonId,
    required bool completed,
    int? positionSeconds,
  }) async {
    final existing = await forLesson(lessonId);
    final position = positionSeconds ?? existing?.positionSeconds ?? 0;
    await saveProgress(lessonId: lessonId, positionSeconds: position, completed: completed);
  }
}
