import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/view_models.dart';
import '../../data/repositories/bookmark_repository.dart';
import '../../data/repositories/course_repository.dart';
import '../../data/sync/sync_controller.dart';
import '../../shared/widgets/course_card.dart';
import '../../shared/widgets/sync_status_banner.dart';
import 'course_detail_page.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final courseRepository = context.read<CourseRepository>();
    final bookmarkRepository = context.read<BookmarkRepository>();

    return Scaffold(
      appBar: AppBar(title: const Text('Explore courses')),
      body: Column(
        children: [
          const SyncStatusBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search courses, categories, instructors…',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<CatalogCourse>>(
              stream: courseRepository.watchCatalog(query: _query),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final courses = snapshot.data!;
                if (courses.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.search_off_rounded, size: 44, color: scheme.onSurfaceVariant),
                          const SizedBox(height: 12),
                          Text(
                            _query.trim().isEmpty
                                ? 'No courses available yet'
                                : 'No courses match "${_query.trim()}"',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _query.trim().isEmpty
                                ? 'Pull down to sync the latest catalog.'
                                : 'Try a different title, category or instructor. Search works offline on synced courses.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
                          ),
                          const SizedBox(height: 14),
                          if (_query.trim().isNotEmpty)
                            OutlinedButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              child: const Text('Clear search'),
                            ),
                        ],
                      ),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () => context.read<SyncController>().syncNow(),
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: courses.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = courses[index];
                      return CatalogCourseCard(
                        item: item,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => CourseDetailPage(courseId: item.course.id),
                            ),
                          );
                        },
                        onToggleBookmark: () => bookmarkRepository.toggle(item.course.id),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
