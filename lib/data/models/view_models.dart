import '../db/app_database.dart';

class CatalogCourse {
  const CatalogCourse({
    required this.course,
    required this.isBookmarked,
    required this.isEnrolled,
  });

  final CourseRow course;
  final bool isBookmarked;
  final bool isEnrolled;
}

class EnrolledCourseSummary {
  const EnrolledCourseSummary({
    required this.course,
    required this.totalLessons,
    required this.completedLessons,
    required this.enrolledAt,
  });

  final CourseRow course;
  final int totalLessons;
  final int completedLessons;
  final DateTime enrolledAt;

  int get percent {
    if (totalLessons <= 0) return 0;
    return ((completedLessons * 100) / totalLessons).round().clamp(0, 100);
  }
}

class ContinueLearningItem {
  const ContinueLearningItem({
    required this.course,
    required this.lesson,
    required this.progress,
  });

  final CourseRow course;
  final LessonRow lesson;
  final ProgressRow progress;
}

class CourseDetailData {
  const CourseDetailData({
    required this.course,
    required this.isEnrolled,
    required this.isBookmarked,
    required this.lessons,
    required this.progressByLesson,
    required this.completedLessons,
  });

  final CourseRow course;
  final bool isEnrolled;
  final bool isBookmarked;
  final List<LessonRow> lessons;
  final Map<String, ProgressRow> progressByLesson;
  final int completedLessons;

  int get totalLessons => lessons.length;
  int get percent {
    if (totalLessons == 0) return 0;
    return ((completedLessons * 100) / totalLessons).round().clamp(0, 100);
  }
}

class LessonDetailData {
  const LessonDetailData({
    required this.lesson,
    required this.course,
    required this.progress,
    required this.isEnrolled,
  });

  final LessonRow lesson;
  final CourseRow? course;
  final ProgressRow? progress;
  final bool isEnrolled;
}

class NoteListItem {
  const NoteListItem({
    required this.note,
    required this.lesson,
    required this.course,
    required this.pending,
  });

  final NoteRow note;
  final LessonRow? lesson;
  final CourseRow? course;
  final bool pending;
}

class BookmarkedCourse {
  const BookmarkedCourse({
    required this.course,
    required this.isEnrolled,
  });

  final CourseRow course;
  final bool isEnrolled;
}

