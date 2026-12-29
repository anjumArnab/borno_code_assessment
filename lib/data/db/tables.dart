import 'package:drift/drift.dart';

@DataClassName('CourseRow')
class Courses extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get category => text().withDefault(const Constant(''))();
  TextColumn get level => text().withDefault(const Constant('beginner'))();
  TextColumn get status => text().withDefault(const Constant('published'))();
  TextColumn get thumbnailUrl => text().nullable()();
  TextColumn get instructorId => text().withDefault(const Constant(''))();
  TextColumn get instructorName => text().withDefault(const Constant(''))();
  IntColumn get lessonCount => integer().withDefault(const Constant(0))();
  IntColumn get studentCount => integer().withDefault(const Constant(0))();
  IntColumn get price => integer().withDefault(const Constant(0))();
  RealColumn get ratingAverage => real().nullable()();
  IntColumn get ratingCount => integer().withDefault(const Constant(0))();
  IntColumn get rev => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('LessonRow')
@TableIndex(name: 'idx_lessons_course', columns: {#courseId})
class Lessons extends Table {
  TextColumn get id => text()();
  TextColumn get courseId => text()();
  TextColumn get title => text()();
  TextColumn get type => text().withDefault(const Constant('video'))();
  TextColumn get content => text().nullable()();
  TextColumn get mediaId => text().nullable()();
  IntColumn get durationSeconds => integer().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  BoolColumn get isPreview => boolean().withDefault(const Constant(false))();
  BoolColumn get isLocked => boolean().withDefault(const Constant(false))();
  IntColumn get rev => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('EnrollmentRow')
@TableIndex(name: 'idx_enrollments_course', columns: {#courseId}, unique: true)
class Enrollments extends Table {
  TextColumn get id => text()();
  TextColumn get courseId => text()();
  IntColumn get rev => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ProgressRow')
@TableIndex(name: 'idx_progress_lesson', columns: {#lessonId}, unique: true)
class ProgressEntries extends Table {
  TextColumn get id => text()();
  TextColumn get lessonId => text()();
  IntColumn get positionSeconds => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('in_progress'))();
  IntColumn get rev => integer().withDefault(const Constant(0))();
  DateTimeColumn get clientUpdatedAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('NoteRow')
@TableIndex(name: 'idx_notes_lesson', columns: {#lessonId})
class Notes extends Table {
  TextColumn get id => text()();
  TextColumn get lessonId => text()();
  TextColumn get body => text()();
  IntColumn get atSeconds => integer().nullable()();
  IntColumn get rev => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BookmarkRow')
@TableIndex(name: 'idx_bookmarks_course', columns: {#courseId}, unique: true)
class Bookmarks extends Table {
  TextColumn get id => text()();
  TextColumn get courseId => text()();
  IntColumn get rev => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('QueuedMutation')
@TableIndex(name: 'idx_queue_entity', columns: {#entity, #entityKey})
@TableIndex(name: 'idx_queue_created', columns: {#createdAt})
class SyncQueue extends Table {
  TextColumn get id => text()();
  TextColumn get type => text()();
  TextColumn get entity => text()();
  TextColumn get entityKey => text()();
  TextColumn get payload => text()();
  IntColumn get baseRev => integer().nullable()();
  TextColumn get rollbackPayload => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('MetaEntry')
class SyncMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text().nullable()();

  @override
  Set<Column> get primaryKey => {key};
}
