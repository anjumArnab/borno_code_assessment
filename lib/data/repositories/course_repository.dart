import 'dart:async';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/iterables.dart';
import '../../core/utils/stream_combine.dart';
import '../db/app_database.dart';
import '../models/view_models.dart';
import '../sync/sync_scheduler.dart';

class CourseRepository {
  CourseRepository({
    required AppDatabase db,
    required SyncScheduler scheduler,
    Uuid? uuid,
  })  : _db = db,
        _scheduler = scheduler,
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final SyncScheduler _scheduler;
  final Uuid _uuid;

  Stream<List<CatalogCourse>> watchCatalog({String query = ''}) {
    final select = _db.select(_db.courses).join([
      leftOuterJoin(_db.bookmarks, _db.bookmarks.courseId.equalsExp(_db.courses.id)),
      leftOuterJoin(_db.enrollments, _db.enrollments.courseId.equalsExp(_db.courses.id)),
    ]);
    select.where(_db.courses.status.equals('published'));

    final trimmed = query.trim().toLowerCase();
    if (trimmed.isNotEmpty) {
      final pattern = '%$trimmed%';
      select.where(
        _db.courses.title.lower().like(pattern) |
            _db.courses.category.lower().like(pattern) |
            _db.courses.instructorName.lower().like(pattern),
      );
    }
    select.orderBy([OrderingTerm.asc(_db.courses.title)]);

    return select.watch().map((rows) {
      return rows.map((row) {
        return CatalogCourse(
          course: row.readTable(_db.courses),
          isBookmarked: row.readTableOrNull(_db.bookmarks) != null,
          isEnrolled: row.readTableOrNull(_db.enrollments) != null,
        );
      }).toList(growable: false);
    });
  }

  Stream<List<CourseRow>> watchCourses() {
    return (_db.select(_db.courses)..orderBy([(t) => OrderingTerm.asc(t.title)]))
        .watch();
  }

  Stream<CourseDetailData?> watchCourseDetail(String courseId) {
    final courseStream = (_db.select(_db.courses)..where((t) => t.id.equals(courseId)))
        .watchSingleOrNull();
    final lessonsStream = (_db.select(_db.lessons)
          ..where((t) => t.courseId.equals(courseId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.position),
            (t) => OrderingTerm.asc(t.title),
          ]))
        .watch();
    final enrollmentStream =
        (_db.select(_db.enrollments)..where((t) => t.courseId.equals(courseId)))
            .watchSingleOrNull();
    final bookmarkStream =
        (_db.select(_db.bookmarks)..where((t) => t.courseId.equals(courseId)))
            .watchSingleOrNull();
    final progressStream = _db.select(_db.progressEntries).watch();

    return combineLatest5(
      courseStream,
      lessonsStream,
      enrollmentStream,
      bookmarkStream,
      progressStream,
      (course, lessons, enrollment, bookmark, progress) {
        if (course == null) return null;
        final lessonIds = lessons.map((lesson) => lesson.id).toSet();
        final progressByLesson = <String, ProgressRow>{
          for (final entry in progress)
            if (lessonIds.contains(entry.lessonId)) entry.lessonId: entry,
        };
        final completed = progressByLesson.values
            .where((entry) => entry.status == 'completed')
            .length;
        return CourseDetailData(
          course: course,
          isEnrolled: enrollment != null,
          isBookmarked: bookmark != null,
          lessons: lessons,
          progressByLesson: progressByLesson,
          completedLessons: completed,
        );
      },
    );
  }

  Stream<List<EnrolledCourseSummary>> watchEnrolledCourses() {
    final enrolledStream = _db.select(_db.enrollments).join([
      innerJoin(_db.courses, _db.courses.id.equalsExp(_db.enrollments.courseId)),
    ])
      ..orderBy([OrderingTerm.desc(_db.enrollments.createdAt)]);

    return combineLatest3(
      enrolledStream.watch(),
      _db.select(_db.lessons).watch(),
      _db.select(_db.progressEntries).watch(),
      (joinedRows, lessons, progress) {
        final lessonsByCourse = <String, List<LessonRow>>{};
        for (final lesson in lessons) {
          lessonsByCourse.putIfAbsent(lesson.courseId, () => []).add(lesson);
        }
        final completedLessonIds = <String>{
          for (final entry in progress)
            if (entry.status == 'completed') entry.lessonId,
        };

        return joinedRows.map((row) {
          final enrollment = row.readTable(_db.enrollments);
          final course = row.readTable(_db.courses);
          final courseLessons = lessonsByCourse[course.id] ?? const <LessonRow>[];
          final completed =
              courseLessons.where((lesson) => completedLessonIds.contains(lesson.id)).length;
          return EnrolledCourseSummary(
            course: course,
            totalLessons:
                courseLessons.isNotEmpty ? courseLessons.length : course.lessonCount,
            completedLessons: completed,
            enrolledAt: enrollment.createdAt,
          );
        }).toList(growable: false);
      },
    );
  }

  Stream<ContinueLearningItem?> watchContinueLearning() {
    return combineLatest3(
      _db.select(_db.progressEntries).watch(),
      _db.select(_db.lessons).watch(),
      _db.select(_db.courses).watch(),
      (progressEntries, lessons, courses) {
        ProgressRow? latest;
        for (final entry in progressEntries) {
          if (entry.status == 'completed' || entry.positionSeconds <= 0) continue;
          if (latest == null || entry.clientUpdatedAt.isAfter(latest.clientUpdatedAt)) {
            latest = entry;
          }
        }
        final current = latest;
        if (current == null) return null;
        final lesson = firstWhereOrNull(lessons, (l) => l.id == current.lessonId);
        if (lesson == null) return null;
        final course = firstWhereOrNull(courses, (c) => c.id == lesson.courseId);
        if (course == null) return null;

        return ContinueLearningItem(course: course, lesson: lesson, progress: current);
      },
    );
  }

  Future<void> enroll(String courseId) async {
    final existing =
        await (_db.select(_db.enrollments)..where((t) => t.courseId.equals(courseId)))
            .getSingleOrNull();
    if (existing != null) return;

    final now = DateTime.now().toUtc();
    final mutationId = _uuid.v4();
    await _db.transaction(() async {
      await _db.into(_db.enrollments).insert(
            EnrollmentRow(
              id: _uuid.v4(),
              courseId: courseId,
              rev: 0,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _db.enqueueMutation(
        mutationId: mutationId,
        type: 'enrollment.upsert',
        entity: 'enrollment',
        entityKey: courseId,
        data: {'courseId': courseId},
        rollback: null,
      );
    });
    _scheduler.scheduleSync();
  }

  Future<void> leaveCourse(String courseId) async {
    final existing =
        await (_db.select(_db.enrollments)..where((t) => t.courseId.equals(courseId)))
            .getSingleOrNull();
    if (existing == null) return;

    final mutationId = _uuid.v4();
    await _db.transaction(() async {
      await (_db.delete(_db.enrollments)..where((t) => t.courseId.equals(courseId))).go();
      await _db.enqueueMutation(
        mutationId: mutationId,
        type: 'enrollment.delete',
        entity: 'enrollment',
        entityKey: courseId,
        data: {'courseId': courseId},
        rollback: enrollmentRowToApiJson(existing),
      );
    });
    _scheduler.scheduleSync();
  }
}
