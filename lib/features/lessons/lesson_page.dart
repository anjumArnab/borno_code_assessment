import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/formatters.dart';
import '../../data/models/view_models.dart';
import '../../data/repositories/lesson_repository.dart';
import '../../data/repositories/progress_repository.dart';
import '../../shared/widgets/sync_status_banner.dart';

class LessonPage extends StatefulWidget {
  const LessonPage({
    super.key,
    required this.lessonId,
    required this.courseId,
  });

  final String lessonId;
  final String courseId;

  @override
  State<LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<LessonPage> {
  late final ProgressRepository _progressRepository;
  late final LessonRepository _lessonRepository;

  @override
  void initState() {
    super.initState();
    _progressRepository = context.read<ProgressRepository>();
    _lessonRepository = context.read<LessonRepository>();
  }

  Future<void> _toggleCompleted(bool completed) async {
    await _progressRepository.setCompleted(
      lessonId: widget.lessonId,
      completed: completed,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<LessonDetailData?>(
      stream: _lessonRepository.watchLessonDetail(widget.lessonId),
      builder: (context, snapshot) {
        final data = snapshot.data;
        final lesson = data?.lesson;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              lesson?.title ?? 'Lesson',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          body: Column(
            children: [
              const SyncStatusBanner(),
              Expanded(
                child: data == null || lesson == null
                    ? _UnavailableLesson(
                        hasError: snapshot.hasError,
                        onBack: () => Navigator.of(context).maybePop(),
                      )
                    : _buildContent(context, data),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, LessonDetailData data) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final lesson = data.lesson;
    final course = data.course;
    final locked = !data.isEnrolled && lesson.isLocked && !lesson.isPreview;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
      children: [
        if (course != null) ...[
          Text(
            course.title.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          lesson.title,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            height: 1.2,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _InfoChip(icon: _typeIcon(lesson.type), label: formatLessonType(lesson.type)),
            if (lesson.durationSeconds != null && lesson.durationSeconds! > 0)
              _InfoChip(
                icon: Icons.schedule_rounded,
                label: formatTime(lesson.durationSeconds!),
              ),
            if (data.isEnrolled)
              _InfoChip(icon: Icons.school_outlined, label: 'Enrolled'),
            if (data.progress?.status == 'completed')
              _InfoChip(
                icon: Icons.check_circle_rounded,
                label: 'Completed',
                color: scheme.primaryContainer,
                textColor: scheme.onPrimaryContainer,
              ),
          ],
        ),
        const SizedBox(height: 18),
        if (locked)
          _LockedLessonCard(
            isPreview: lesson.isPreview,
            onBack: () => Navigator.of(context).maybePop(),
          )
        else ...[
          if (lesson.type == 'article')
            _ArticleBody(content: lesson.content ?? '')
          else
            _UnsupportedLessonCard(type: lesson.type),
          const SizedBox(height: 16),
          _CompletionButton(
            completed: data.progress?.status == 'completed',
            onPressed: () => _toggleCompleted(data.progress?.status != 'completed'),
          ),
        ],
      ],
    );
  }

  IconData _typeIcon(String type) {
    switch (type) {
      case 'video':
        return Icons.play_circle_outline_rounded;
      case 'audio':
        return Icons.headphones_rounded;
      case 'article':
        return Icons.article_outlined;
      default:
        return Icons.play_lesson_outlined;
    }
  }
}

class _UnavailableLesson extends StatelessWidget {
  const _UnavailableLesson({required this.hasError, required this.onBack});

  final bool hasError;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasError ? Icons.error_outline_rounded : Icons.hourglass_empty_rounded,
              size: 44,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'This lesson is not available offline yet.',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Connect to the internet and sync, then try again.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onBack, child: const Text('Go back')),
          ],
        ),
      ),
    );
  }
}

class _LockedLessonCard extends StatelessWidget {
  const _LockedLessonCard({required this.isPreview, required this.onBack});

  final bool isPreview;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.lock_outline_rounded, size: 38, color: scheme.primary),
            const SizedBox(height: 10),
            Text(
              isPreview ? 'Preview only' : 'Enroll to unlock this lesson',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Go back to the course page and enroll to open every lesson.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onBack, child: const Text('Back to course')),
          ],
        ),
      ),
    );
  }
}

class _UnsupportedLessonCard extends StatelessWidget {
  const _UnsupportedLessonCard({required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                (type == 'video' || type == 'audio')
                    ? '${formatLessonType(type)} playback isn\'t included in this build. You can still mark the lesson complete.'
                    : '${formatLessonType(type)} lessons are not supported in this version of the app yet. You can still mark the lesson complete.',
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArticleBody extends StatelessWidget {
  const _ArticleBody({required this.content});

  final String content;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final trimmed = content.trim();

    if (trimmed.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Text(
            'This article has no content yet.',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }

    final blocks = <Widget>[];
    final lines = trimmed.split(RegExp(r'\r?\n'));
    final paragraph = <String>[];

    void flushParagraph() {
      if (paragraph.isEmpty) return;
      blocks.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            paragraph.join('\n'),
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.6, fontSize: 15.5),
          ),
        ),
      );
      paragraph.clear();
    }

    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      if (line.trim().isEmpty) {
        flushParagraph();
        continue;
      }
      final headingMatch = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(line.trim());
      if (headingMatch != null) {
        flushParagraph();
        final level = headingMatch.group(1)!.length;
        final text = headingMatch.group(2)!.trim();
        blocks.add(
          Padding(
            padding: EdgeInsets.only(top: blocks.isEmpty ? 0 : 8, bottom: 8),
            child: Text(
              text,
              style: level == 1
                  ? theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.25)
                  : theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.3),
            ),
          ),
        );
        continue;
      }
      final bulletMatch = RegExp(r'^[-*]\s+(.*)$').firstMatch(line.trim());
      if (bulletMatch != null) {
        flushParagraph();
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 6, left: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    bulletMatch.group(1)!,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.5, fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }
      paragraph.add(line);
    }
    flushParagraph();

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: blocks,
        ),
      ),
    );
  }
}

class _CompletionButton extends StatelessWidget {
  const _CompletionButton({required this.completed, required this.onPressed});

  final bool completed;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (completed) {
      return OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(Icons.check_circle_rounded, color: scheme.primary),
        label: const Text('Completed — mark as in progress'),
      );
    }
    return FilledButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.task_alt_rounded),
      label: const Text('Mark as complete'),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({
    required this.icon,
    required this.label,
    this.color,
    this.textColor,
  });

  final IconData icon;
  final String label;
  final Color? color;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = color ?? scheme.surfaceContainerHighest.withValues(alpha: 0.6);
    final foreground = textColor ?? scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: foreground),
          ),
        ],
      ),
    );
  }
}
