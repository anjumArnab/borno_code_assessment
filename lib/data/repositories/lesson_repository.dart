import '../../core/utils/iterables.dart';
import '../../core/utils/stream_combine.dart';
import '../db/app_database.dart';
import '../models/view_models.dart';

class LessonRepository {
  LessonRepository({required AppDatabase db}) : _db = db;

  final AppDatabase _db;

  Stream<LessonDetailData?> watchLessonDetail(String lessonId) {
    final lessonStream = (_db.select(_db.lessons)..where((t) => t.id.equals(lessonId)))
        .watchSingleOrNull();
    final coursesStream = _db.select(_db.courses).watch();
    final progressStream =
        (_db.select(_db.progressEntries)..where((t) => t.lessonId.equals(lessonId)))
            .watchSingleOrNull();
    final enrollmentsStream = _db.select(_db.enrollments).watch();

    return combineLatest4(
      lessonStream,
      coursesStream,
      progressStream,
      enrollmentsStream,
      (lesson, courses, progress, enrollments) {
        if (lesson == null) return null;
        final course = firstWhereOrNull(courses, (c) => c.id == lesson.courseId);
        final isEnrolled = enrollments.any((e) => e.courseId == lesson.courseId);
        return LessonDetailData(
          lesson: lesson,
          course: course,
          progress: progress,
          isEnrolled: isEnrolled,
        );
      },
    );
  }
}
