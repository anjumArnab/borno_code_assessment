import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';

import '../models/sync_models.dart';
import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Courses,
    Lessons,
    Enrollments,
    ProgressEntries,
    Notes,
    Bookmarks,
    SyncQueue,
    SyncMeta,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  static const String metaCursor = 'cursor';
  static const String metaLastSyncedAt = 'lastSyncedAt';
  static const String metaCurrentUserId = 'currentUserId';

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'borno_lms',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );
  }

  @override
  int get schemaVersion => 1;

  Future<String?> getMeta(String key) async {
    final row = await (select(syncMeta)..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setMeta(String key, String? value) async {
    if (value == null) {
      await (delete(syncMeta)..where((t) => t.key.equals(key))).go();
    } else {
      await into(syncMeta).insertOnConflictUpdate(
        SyncMetaCompanion.insert(key: key, value: Value(value)),
      );
    }
  }

  Future<String?> get cursor => getMeta(metaCursor);

  Future<DateTime?> get lastSyncedAt async {
    final raw = await getMeta(metaLastSyncedAt);
    if (raw == null) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  Future<void> setLastSyncedAt(DateTime time) =>
      setMeta(metaLastSyncedAt, time.toUtc().toIso8601String());

  Future<void> clearAllUserData() {
    return transaction(() async {
      await delete(courses).go();
      await delete(lessons).go();
      await delete(enrollments).go();
      await delete(progressEntries).go();
      await delete(notes).go();
      await delete(bookmarks).go();
      await delete(syncQueue).go();
      await delete(syncMeta).go();
    });
  }

  Future<void> enqueueMutation({
    required String mutationId,
    required String type,
    required String entity,
    required String entityKey,
    required Map<String, dynamic> data,
    int? baseRev,
    Map<String, dynamic>? rollback,
    bool coalesce = false,
    DateTime? createdAt,
  }) {
    return transaction(() async {
      if (coalesce) {
        final existing = await (select(syncQueue)
              ..where((t) =>
                  t.entity.equals(entity) &
                  t.entityKey.equals(entityKey) &
                  t.type.equals(type) &
                  t.status.equals('pending'))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)])
              ..limit(1))
            .getSingleOrNull();
        if (existing != null) {
          await (update(syncQueue)..where((t) => t.id.equals(existing.id))).write(
            SyncQueueCompanion(
              payload: Value(jsonEncode(data)),
              attempts: const Value(0),
              lastError: const Value(null),
            ),
          );
          return;
        }
      }
      await into(syncQueue).insert(
        SyncQueueCompanion.insert(
          id: mutationId,
          type: type,
          entity: entity,
          entityKey: entityKey,
          payload: jsonEncode(data),
          baseRev: Value(baseRev),
          rollbackPayload: Value(rollback == null ? null : jsonEncode(rollback)),
          createdAt: createdAt?.toUtc() ?? DateTime.now().toUtc(),
        ),
      );
    });
  }

  Future<List<QueuedMutation>> pendingBatch(int limit) {
    return (select(syncQueue)
          ..where((t) => t.status.equals('pending'))
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ])
          ..limit(limit))
        .get();
  }

  Future<void> markSending(List<String> ids) async {
    if (ids.isEmpty) return;
    await (update(syncQueue)..where((t) => t.id.isIn(ids))).write(
      const SyncQueueCompanion(status: Value('sending')),
    );
  }

  Future<void> resetSendingMutations() async {
    await (update(syncQueue)..where((t) => t.status.equals('sending'))).write(
      const SyncQueueCompanion(status: Value('pending')),
    );
  }

  Future<void> deleteMutation(String mutationId) async {
    await (delete(syncQueue)..where((t) => t.id.equals(mutationId))).go();
  }

  Future<void> markMutationPending(String mutationId) async {
    await (update(syncQueue)..where((t) => t.id.equals(mutationId))).write(
      const SyncQueueCompanion(status: Value('pending')),
    );
  }

  Future<QueuedMutation?> getMutation(String mutationId) {
    return (select(syncQueue)..where((t) => t.id.equals(mutationId))).getSingleOrNull();
  }

  Future<List<QueuedMutation>> outstandingMutations(String entity, String entityKey) {
    return (select(syncQueue)
          ..where((t) => t.entity.equals(entity) & t.entityKey.equals(entityKey))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  Future<void> removeOutstandingFor(
    String entity,
    String entityKey, {
    List<String>? types,
    String? excludeId,
  }) async {
    final query = delete(syncQueue)
      ..where((t) => t.entity.equals(entity) & t.entityKey.equals(entityKey));
    if (types != null) query.where((t) => t.type.isIn(types));
    if (excludeId != null) query.where((t) => t.id.isNotValue(excludeId));
    await query.go();
  }

  Future<bool> hasOutstandingMutation(
    String entity,
    String entityKey, {
    List<String>? types,
    String? excludeId,
  }) async {
    final rows = await (select(syncQueue)
          ..where((t) => t.entity.equals(entity) & t.entityKey.equals(entityKey)))
        .get();
    return rows.any((row) {
      if (excludeId != null && row.id == excludeId) return false;
      if (types != null && !types.contains(row.type)) return false;
      return true;
    });
  }

  Stream<int> watchPendingCount() {
    return (select(syncQueue)..where((t) => t.status.equals('pending')))
        .watch()
        .map((rows) => rows.length);
  }

  Stream<Set<String>> watchOutstandingKeys() {
    return select(syncQueue).watch().map(
          (rows) => rows.map((r) => '${r.entity}:${r.entityKey}').toSet(),
        );
  }

  Future<void> applySyncPage(List<SyncChange> changes, String cursor) {
    return transaction(() async {
      for (final change in changes) {
        try {
          await _applyChange(change);
        } catch (error) {
          debugPrint('Skipping invalid sync change ${change.entity}/${change.id}: $error');
        }
      }
      await setMeta(metaCursor, cursor);
    });
  }

  Future<void> _applyChange(SyncChange change) async {
    final record = change.record;
    switch (change.entity) {
      case 'course':
        if (change.isDelete) {
          await _deleteCourse(change.id);
        } else if (record != null) {
          await _upsertCourse(record);
        }
        break;
      case 'lesson':
        if (change.isDelete) {
          await _deleteLesson(change.id);
        } else if (record != null) {
          await _upsertLesson(record);
        }
        break;
      case 'enrollment':
        if (change.isDelete) {
          await _deleteEnrollment(change.id);
        } else if (record != null) {
          await _upsertEnrollment(record);
        }
        break;
      case 'progress':
        if (change.isDelete) {
          await _deleteProgress(change.id);
        } else if (record != null) {
          await _upsertProgress(record);
        }
        break;
      case 'note':
        if (change.isDelete) {
          await _deleteNoteFromServer(change.id);
        } else if (record != null) {
          await _upsertNote(record);
        }
        break;
      case 'bookmark':
        if (change.isDelete) {
          await _deleteBookmark(change.id);
        } else if (record != null) {
          await _upsertBookmark(record);
        }
        break;
    }
  }

  Future<void> applyServerRecord(String entity, Map<String, dynamic> record) async {
    switch (entity) {
      case 'course':
        await _upsertCourse(record);
        break;
      case 'lesson':
        await _upsertLesson(record);
        break;
      case 'enrollment':
        await _upsertEnrollment(record, respectPending: false);
        break;
      case 'progress':
        await _upsertProgress(record, respectPending: false);
        break;
      case 'note':
        await _upsertNote(record, respectPending: false);
        break;
      case 'bookmark':
        await _upsertBookmark(record, respectPending: false);
        break;
    }
  }

  Future<void> restoreRollback({
    required String entity,
    required String entityKey,
    Map<String, dynamic>? previous,
  }) async {
    if (previous == null) {
      switch (entity) {
        case 'note':
          await (delete(notes)..where((t) => t.id.equals(entityKey))).go();
          break;
        case 'progress':
          await (delete(progressEntries)..where((t) => t.lessonId.equals(entityKey))).go();
          break;
        case 'enrollment':
          await (delete(enrollments)..where((t) => t.courseId.equals(entityKey))).go();
          break;
        case 'bookmark':
          await (delete(bookmarks)..where((t) => t.courseId.equals(entityKey))).go();
          break;
      }
      return;
    }
    await applyServerRecord(entity, previous);
  }

  Future<void> reconcileFullSnapshot(Map<String, Set<String>> seenByEntity) {
    return transaction(() async {
      final seenCourses = seenByEntity['course'] ?? const <String>{};
      for (final row in await select(courses).get()) {
        if (!seenCourses.contains(row.id)) {
          await _deleteCourse(row.id);
        }
      }

      final seenLessons = seenByEntity['lesson'] ?? const <String>{};
      for (final row in await select(lessons).get()) {
        if (!seenLessons.contains(row.id)) {
          await (delete(lessons)..where((t) => t.id.equals(row.id))).go();
        }
      }

      final seenNotes = seenByEntity['note'] ?? const <String>{};
      for (final row in await select(notes).get()) {
        if (seenNotes.contains(row.id)) continue;
        if (await hasOutstandingMutation('note', row.id)) continue;
        await (delete(notes)..where((t) => t.id.equals(row.id))).go();
      }

      final seenProgress = seenByEntity['progress'] ?? const <String>{};
      for (final row in await select(progressEntries).get()) {
        if (seenProgress.contains(row.id)) continue;
        if (await hasOutstandingMutation('progress', row.lessonId)) continue;
        await (delete(progressEntries)..where((t) => t.id.equals(row.id))).go();
      }

      final seenEnrollments = seenByEntity['enrollment'] ?? const <String>{};
      for (final row in await select(enrollments).get()) {
        if (seenEnrollments.contains(row.id)) continue;
        if (await hasOutstandingMutation('enrollment', row.courseId)) continue;
        await (delete(enrollments)..where((t) => t.id.equals(row.id))).go();
      }

      final seenBookmarks = seenByEntity['bookmark'] ?? const <String>{};
      for (final row in await select(bookmarks).get()) {
        if (seenBookmarks.contains(row.id)) continue;
        if (await hasOutstandingMutation('bookmark', row.courseId)) continue;
        await (delete(bookmarks)..where((t) => t.id.equals(row.id))).go();
      }
    });
  }

  Future<void> _upsertCourse(Map<String, dynamic> r) async {
    await into(courses).insertOnConflictUpdate(_courseCompanion(r));
  }

  Future<void> _deleteCourse(String id) async {
    await (delete(lessons)..where((t) => t.courseId.equals(id))).go();
    await (delete(courses)..where((t) => t.id.equals(id))).go();
  }

  Future<void> _upsertLesson(Map<String, dynamic> r) async {
    await into(lessons).insertOnConflictUpdate(_lessonCompanion(r));
  }

  Future<void> _deleteLesson(String id) async {
    await (delete(progressEntries)..where((t) => t.lessonId.equals(id))).go();
    await (delete(notes)..where((t) => t.lessonId.equals(id))).go();
    await (delete(lessons)..where((t) => t.id.equals(id))).go();
  }

  Future<void> _upsertEnrollment(Map<String, dynamic> r, {bool respectPending = true}) async {
    final id = _requireString(r, 'id');
    final courseId = _requireString(r, 'courseId');
    if (respectPending && await hasOutstandingMutation('enrollment', courseId)) return;
    final existing = await (select(enrollments)..where((t) => t.courseId.equals(courseId)))
        .getSingleOrNull();
    if (existing != null && existing.id != id) {
      await (delete(enrollments)..where((t) => t.id.equals(existing.id))).go();
    }
    await into(enrollments).insertOnConflictUpdate(_enrollmentCompanion(r, id: id, courseId: courseId));
  }

  Future<void> _deleteEnrollment(String id) async {
    final existing =
        await (select(enrollments)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) return;
    if (await hasOutstandingMutation('enrollment', existing.courseId)) return;
    await (delete(enrollments)..where((t) => t.id.equals(id))).go();
  }

  Future<void> _upsertProgress(Map<String, dynamic> r, {bool respectPending = true}) async {
    final id = _requireString(r, 'id');
    final lessonId = _requireString(r, 'lessonId');
    if (respectPending && await hasOutstandingMutation('progress', lessonId)) return;
    final existing =
        await (select(progressEntries)..where((t) => t.lessonId.equals(lessonId)))
            .getSingleOrNull();
    if (existing != null && existing.id != id) {
      await (delete(progressEntries)..where((t) => t.id.equals(existing.id))).go();
    }
    await into(progressEntries).insertOnConflictUpdate(
      _progressCompanion(r, id: id, lessonId: lessonId),
    );
  }

  Future<void> _deleteProgress(String id) async {
    final existing =
        await (select(progressEntries)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) return;
    if (await hasOutstandingMutation('progress', existing.lessonId)) return;
    await (delete(progressEntries)..where((t) => t.id.equals(id))).go();
  }

  Future<void> _upsertNote(Map<String, dynamic> r, {bool respectPending = true}) async {
    final id = _requireString(r, 'id');
    if (respectPending && await hasOutstandingMutation('note', id)) return;
    await into(notes).insertOnConflictUpdate(_noteCompanion(r, id: id));
  }

  Future<void> _deleteNoteFromServer(String id) async {
    await (delete(notes)..where((t) => t.id.equals(id))).go();
    await removeOutstandingFor('note', id);
  }

  Future<void> _upsertBookmark(Map<String, dynamic> r, {bool respectPending = true}) async {
    final id = _requireString(r, 'id');
    final courseId = _requireString(r, 'courseId');
    if (respectPending && await hasOutstandingMutation('bookmark', courseId)) return;
    final existing =
        await (select(bookmarks)..where((t) => t.courseId.equals(courseId))).getSingleOrNull();
    if (existing != null && existing.id != id) {
      await (delete(bookmarks)..where((t) => t.id.equals(existing.id))).go();
    }
    await into(bookmarks).insertOnConflictUpdate(_bookmarkCompanion(r, id: id, courseId: courseId));
  }

  Future<void> _deleteBookmark(String id) async {
    final existing =
        await (select(bookmarks)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) return;
    if (await hasOutstandingMutation('bookmark', existing.courseId)) return;
    await (delete(bookmarks)..where((t) => t.id.equals(id))).go();
  }
}

String _requireString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String && value.isNotEmpty) return value;
  throw FormatException('Missing "$key" in $json');
}

String _str(dynamic value, [String fallback = '']) => value is String ? value : fallback;
String? _strOrNull(dynamic value) => value is String ? value : null;
int _int(dynamic value, [int fallback = 0]) =>
    value is int ? value : (value is num ? value.toInt() : fallback);
int? _intOrNull(dynamic value) => value is int ? value : (value is num ? value.toInt() : null);
double? _doubleOrNull(dynamic value) => value is num ? value.toDouble() : null;
bool _bool(dynamic value, [bool fallback = false]) => value is bool ? value : fallback;

DateTime _date(dynamic value) {
  if (value is String) {
    return (DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0)).toUtc();
  }
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
  return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}

CoursesCompanion _courseCompanion(Map<String, dynamic> r) => CoursesCompanion(
      id: Value(_requireString(r, 'id')),
      title: Value(_str(r['title'], 'Untitled course')),
      description: Value(_str(r['description'])),
      category: Value(_str(r['category'])),
      level: Value(_str(r['level'], 'beginner')),
      status: Value(_str(r['status'], 'published')),
      thumbnailUrl: Value(_strOrNull(r['thumbnailUrl'])),
      instructorId: Value(_str(r['instructorId'])),
      instructorName: Value(_str(r['instructorName'], 'Instructor')),
      lessonCount: Value(_int(r['lessonCount'])),
      studentCount: Value(_int(r['studentCount'])),
      price: Value(_int(r['price'])),
      ratingAverage: Value(_doubleOrNull(r['ratingAverage'])),
      ratingCount: Value(_int(r['ratingCount'])),
      rev: Value(_int(r['rev'])),
      createdAt: Value(_date(r['createdAt'])),
      updatedAt: Value(_date(r['updatedAt'])),
    );

LessonsCompanion _lessonCompanion(Map<String, dynamic> r) => LessonsCompanion(
      id: Value(_requireString(r, 'id')),
      courseId: Value(_requireString(r, 'courseId')),
      title: Value(_str(r['title'], 'Untitled lesson')),
      type: Value(_str(r['type'], 'video')),
      content: Value(_strOrNull(r['content'])),
      mediaId: Value(_strOrNull(r['mediaId'])),
      durationSeconds: Value(_intOrNull(r['durationSeconds'])),
      position: Value(_int(r['position'])),
      isPreview: Value(_bool(r['isPreview'])),
      isLocked: Value(_bool(r['isLocked'])),
      rev: Value(_int(r['rev'])),
      createdAt: Value(_date(r['createdAt'])),
      updatedAt: Value(_date(r['updatedAt'])),
    );

EnrollmentsCompanion _enrollmentCompanion(
  Map<String, dynamic> r, {
  required String id,
  required String courseId,
}) =>
    EnrollmentsCompanion(
      id: Value(id),
      courseId: Value(courseId),
      rev: Value(_int(r['rev'])),
      createdAt: Value(_date(r['createdAt'])),
      updatedAt: Value(_date(r['updatedAt'])),
    );

ProgressEntriesCompanion _progressCompanion(
  Map<String, dynamic> r, {
  required String id,
  required String lessonId,
}) =>
    ProgressEntriesCompanion(
      id: Value(id),
      lessonId: Value(lessonId),
      positionSeconds: Value(_int(r['positionSeconds'])),
      status: Value(_str(r['status'], 'in_progress')),
      rev: Value(_int(r['rev'])),
      clientUpdatedAt: Value(_date(r['clientUpdatedAt'])),
      updatedAt: Value(_date(r['updatedAt'])),
    );

NotesCompanion _noteCompanion(Map<String, dynamic> r, {required String id}) => NotesCompanion(
      id: Value(id),
      lessonId: Value(_requireString(r, 'lessonId')),
      body: Value(_str(r['body'])),
      atSeconds: Value(_intOrNull(r['atSeconds'])),
      rev: Value(_int(r['rev'])),
      createdAt: Value(_date(r['createdAt'])),
      updatedAt: Value(_date(r['updatedAt'])),
    );

BookmarksCompanion _bookmarkCompanion(
  Map<String, dynamic> r, {
  required String id,
  required String courseId,
}) =>
    BookmarksCompanion(
      id: Value(id),
      courseId: Value(courseId),
      rev: Value(_int(r['rev'])),
      createdAt: Value(_date(r['createdAt'])),
      updatedAt: Value(_date(r['updatedAt'])),
    );

Map<String, dynamic> progressRowToApiJson(ProgressRow row) => {
      'id': row.id,
      'lessonId': row.lessonId,
      'positionSeconds': row.positionSeconds,
      'status': row.status,
      'rev': row.rev,
      'clientUpdatedAt': row.clientUpdatedAt.toUtc().toIso8601String(),
      'updatedAt': row.updatedAt.toUtc().toIso8601String(),
    };

Map<String, dynamic> noteRowToApiJson(NoteRow row) => {
      'id': row.id,
      'lessonId': row.lessonId,
      'body': row.body,
      'atSeconds': row.atSeconds,
      'rev': row.rev,
      'createdAt': row.createdAt.toUtc().toIso8601String(),
      'updatedAt': row.updatedAt.toUtc().toIso8601String(),
    };

Map<String, dynamic> enrollmentRowToApiJson(EnrollmentRow row) => {
      'id': row.id,
      'courseId': row.courseId,
      'rev': row.rev,
      'createdAt': row.createdAt.toUtc().toIso8601String(),
      'updatedAt': row.updatedAt.toUtc().toIso8601String(),
    };

Map<String, dynamic> bookmarkRowToApiJson(BookmarkRow row) => {
      'id': row.id,
      'courseId': row.courseId,
      'rev': row.rev,
      'createdAt': row.createdAt.toUtc().toIso8601String(),
      'updatedAt': row.updatedAt.toUtc().toIso8601String(),
    };
