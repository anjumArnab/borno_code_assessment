import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';
import '../models/view_models.dart';
import '../sync/sync_scheduler.dart';

class BookmarkRepository {
  BookmarkRepository({
    required AppDatabase db,
    required SyncScheduler scheduler,
    Uuid? uuid,
  })  : _db = db,
        _scheduler = scheduler,
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final SyncScheduler _scheduler;
  final Uuid _uuid;

  Stream<List<BookmarkedCourse>> watchBookmarkedCourses() {
    final query = _db.select(_db.bookmarks).join([
      innerJoin(_db.courses, _db.courses.id.equalsExp(_db.bookmarks.courseId)),
      leftOuterJoin(_db.enrollments, _db.enrollments.courseId.equalsExp(_db.bookmarks.courseId)),
    ])
      ..orderBy([OrderingTerm.desc(_db.bookmarks.createdAt)]);

    return query.watch().map((rows) {
      return rows.map((row) {
        return BookmarkedCourse(
          course: row.readTable(_db.courses),
          isEnrolled: row.readTableOrNull(_db.enrollments) != null,
        );
      }).toList(growable: false);
    });
  }

  Future<bool> isBookmarked(String courseId) async {
    final row =
        await (_db.select(_db.bookmarks)..where((t) => t.courseId.equals(courseId)))
            .getSingleOrNull();
    return row != null;
  }

  Future<void> toggle(String courseId) async {
    final existing =
        await (_db.select(_db.bookmarks)..where((t) => t.courseId.equals(courseId)))
            .getSingleOrNull();

    final now = DateTime.now().toUtc();
    if (existing == null) {
      final mutationId = _uuid.v4();
      await _db.transaction(() async {
        await _db.into(_db.bookmarks).insert(
              BookmarkRow(
                id: _uuid.v4(),
                courseId: courseId,
                rev: 0,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _db.enqueueMutation(
          mutationId: mutationId,
          type: 'bookmark.upsert',
          entity: 'bookmark',
          entityKey: courseId,
          data: {'courseId': courseId},
          rollback: null,
        );
      });
    } else {
      final mutationId = _uuid.v4();
      await _db.transaction(() async {
        await (_db.delete(_db.bookmarks)..where((t) => t.courseId.equals(courseId))).go();
        await _db.enqueueMutation(
          mutationId: mutationId,
          type: 'bookmark.delete',
          entity: 'bookmark',
          entityKey: courseId,
          data: {'courseId': courseId},
          rollback: bookmarkRowToApiJson(existing),
        );
      });
    }
    _scheduler.scheduleSync();
  }
}
