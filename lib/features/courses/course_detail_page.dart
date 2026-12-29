import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/formatters.dart';
import '../../core/utils/iterables.dart';
import '../../data/db/app_database.dart';
import '../../data/models/view_models.dart';
import '../../data/repositories/bookmark_repository.dart';
import '../../data/repositories/course_repository.dart';
import '../../shared/widgets/sync_status_banner.dart';
import '../lessons/lesson_page.dart';

class CourseDetailPage extends StatelessWidget {
  const CourseDetailPage({super.key, required this.courseId});

  final String courseId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final repository = context.read<CourseRepository>();
    final bookmarks = context.read<BookmarkRepository>();

    return StreamBuilder<CourseDetailData?>(
      stream: repository.watchCourseDetail(courseId),
      builder: (context, snapshot) {
        final data = snapshot.data;

        return Scaffold(
          appBar: AppBar(
            title: Text(data?.course.title ?? 'Course', maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              if (data != null)
                IconButton(
                  tooltip: data.isBookmarked ? 'Remove from saved' : 'Save course',
                  onPressed: () async {
                    await bookmarks.toggle(courseId);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(data.isBookmarked ? 'Removed from saved courses' : 'Saved to your courses'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                  },
                  icon: Icon(
                    data.isBookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                    color: data.isBookmarked ? scheme.primary : null,
                  ),
                ),
            ],
          ),
          body: Column(
            children: [
              const SyncStatusBanner(),
              Expanded(
                child: data == null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                snapshot.hasError ? Icons.error_outline_rounded : Icons.hourglass_empty_rounded,
                                size: 42,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'This course is not available offline yet.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Connect to the internet and sync to load it.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _CourseDetailBody(data: data),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CourseDetailBody extends StatelessWidget {
  const _CourseDetailBody({required this.data});

  final CourseDetailData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final course = data.course;
    final repository = context.read<CourseRepository>();

    final nextLesson = firstWhereOrNull<LessonRow>(data.lessons, (lesson) {
      final progress = data.progressByLesson[lesson.id];
      return progress == null || progress.status != 'completed';
    });

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _Pill(label: formatLevel(course.level), color: scheme.secondaryContainer, textColor: scheme.onSecondaryContainer),
              if (course.category.isNotEmpty)
                _Pill(label: course.category, color: scheme.primaryContainer, textColor: scheme.onPrimaryContainer),
              _Pill(
                label: formatPrice(course.price),
                color: course.price > 0 ? scheme.tertiaryContainer : scheme.primaryContainer,
                textColor: course.price > 0 ? scheme.onTertiaryContainer : scheme.onPrimaryContainer,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            course.title,
            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.3),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: scheme.primaryContainer,
                child: Icon(Icons.person_rounded, size: 18, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  course.instructorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (course.ratingCount > 0 && course.ratingAverage != null) ...[
                Icon(Icons.star_rounded, size: 17, color: Colors.amber.shade700),
                const SizedBox(width: 3),
                Text(
                  '${course.ratingAverage!.toStringAsFixed(1)} (${course.ratingCount})',
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 10),
              ],
              Icon(Icons.people_outline_rounded, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: 3),
              Text(
                '${course.studentCount}',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          if (course.description.trim().isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              course.description.trim(),
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.5, color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 18),
          if (data.isEnrolled) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('Your progress', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        const Spacer(),
                        Text(
                          '${data.percent}%',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: scheme.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: data.percent / 100,
                        minHeight: 8,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${data.completedLessons} of ${data.totalLessons} lessons completed',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: nextLesson == null && data.lessons.isNotEmpty
                        ? () => _openLesson(context, data.lessons.first)
                        : nextLesson == null
                            ? null
                            : () => _openLesson(context, nextLesson),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(nextLesson == null && data.lessons.isNotEmpty ? 'Review lessons' : 'Continue learning'),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    foregroundColor: scheme.error,
                    side: BorderSide(color: scheme.error.withValues(alpha: 0.5)),
                  ),
                  onPressed: () => _confirmLeave(context, repository),
                  child: const Text('Leave'),
                ),
              ],
            ),
          ] else ...[
            if (course.price <= 0)
              FilledButton.icon(
                onPressed: () async {
                  await repository.enroll(course.id);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text('Enrolled! You can start learning right away — even offline.'),
                        duration: Duration(seconds: 3),
                      ),
                    );
                },
                icon: const Icon(Icons.school_rounded),
                label: const Text('Enroll for free'),
              )
            else
              FilledButton.icon(
                onPressed: () {
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          'Paid checkout (${formatPrice(course.price)}) needs a connection and is not part of this offline milestone.',
                        ),
                      ),
                    );
                },
                icon: const Icon(Icons.lock_outline_rounded),
                label: Text('Buy for ${formatPrice(course.price)}'),
              ),
          ],
          const SizedBox(height: 24),
          Row(
            children: [
              Text(
                'Lessons',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${data.totalLessons}',
                  style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (data.lessons.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'No lessons in this course yet.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            )
          else
            ...List.generate(data.lessons.length, (index) {
              final lesson = data.lessons[index];
              final progress = data.progressByLesson[lesson.id];
              final canOpen = data.isEnrolled || lesson.isPreview || !lesson.isLocked;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _LessonTile(
                  index: index + 1,
                  lesson: lesson,
                  progress: progress,
                  isEnrolled: data.isEnrolled,
                  canOpen: canOpen,
                  onTap: () {
                    if (!canOpen) {
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(content: Text('Enroll in this course to unlock this lesson.')),
                        );
                      return;
                    }
                    _openLesson(context, lesson);
                  },
                ),
              );
            }),
        ],
      ),
    );
  }

  void _openLesson(BuildContext context, LessonRow lesson) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LessonPage(lessonId: lesson.id, courseId: data.course.id),
      ),
    );
  }

  Future<void> _confirmLeave(BuildContext context, CourseRepository repository) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave this course?'),
        content: const Text(
          'You will lose access to its lessons until you enroll again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Stay')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Leave course'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await repository.leaveCourse(data.course.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('You left the course.')));
  }
}

class _LessonTile extends StatelessWidget {
  const _LessonTile({
    required this.index,
    required this.lesson,
    required this.progress,
    required this.isEnrolled,
    required this.canOpen,
    required this.onTap,
  });

  final int index;
  final LessonRow lesson;
  final ProgressRow? progress;
  final bool isEnrolled;
  final bool canOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final completed = progress?.status == 'completed';
    final watchedSeconds = progress?.positionSeconds ?? 0;
    final duration = lesson.durationSeconds ?? 0;
    final inProgress = !completed && watchedSeconds > 0;

    final IconData typeIcon = switch (lesson.type) {
      'video' => Icons.play_circle_outline_rounded,
      'audio' => Icons.headphones_rounded,
      'article' => Icons.article_outlined,
      'pdf' => Icons.picture_as_pdf_outlined,
      _ => Icons.play_lesson_outlined,
    };

    final Widget statusIcon;
    if (completed) {
      statusIcon = Icon(Icons.check_circle_rounded, color: scheme.primary);
    } else if (!canOpen) {
      statusIcon = Icon(Icons.lock_outline_rounded, color: scheme.onSurfaceVariant.withValues(alpha: 0.7));
    } else {
      statusIcon = Icon(typeIcon, color: scheme.primary);
    }

    final subtitleParts = <String>[formatLessonType(lesson.type)];
    if (duration > 0) subtitleParts.add(formatTime(duration));
    if (lesson.isPreview && !isEnrolled) subtitleParts.add('Preview');
    if (inProgress) {
      subtitleParts.add('Resume at ${formatTime(watchedSeconds)}');
    }

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: completed
                      ? scheme.primary
                      : canOpen
                          ? scheme.primaryContainer
                          : scheme.surfaceContainerHighest,
                  shape: BoxShape.circle,
                ),
                child: completed
                    ? Icon(Icons.check_rounded, size: 18, color: scheme.onPrimary)
                    : Text(
                        '$index',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: canOpen ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lesson.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: canOpen ? scheme.onSurface : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitleParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              statusIcon,
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color, required this.textColor});

  final String label;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
      child: Text(
        label,
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: textColor),
      ),
    );
  }
}
