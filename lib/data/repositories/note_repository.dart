import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/stream_combine.dart';
import '../db/app_database.dart';
import '../models/view_models.dart';
import '../sync/sync_scheduler.dart';

class NoteRepository {
  NoteRepository({
    required AppDatabase db,
    required SyncScheduler scheduler,
    Uuid? uuid,
  })  : _db = db,
        _scheduler = scheduler,
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final SyncScheduler _scheduler;
  final Uuid _uuid;

  Stream<List<NoteListItem>> watchAllNotes({String query = ''}) {
    final select = _db.select(_db.notes).join([
      leftOuterJoin(_db.lessons, _db.lessons.id.equalsExp(_db.notes.lessonId)),
      leftOuterJoin(_db.courses, _db.courses.id.equalsExp(_db.lessons.courseId)),
    ]);

    final trimmed = query.trim().toLowerCase();
    if (trimmed.isNotEmpty) {
      final pattern = '%$trimmed%';
      select.where(
        _db.notes.body.lower().like(pattern) |
            _db.lessons.title.lower().like(pattern) |
            _db.courses.title.lower().like(pattern),
      );
    }
    select.orderBy([OrderingTerm.desc(_db.notes.updatedAt)]);

    return _mapNotes(select.watch());
  }

  Stream<List<NoteListItem>> watchNotesForLesson(String lessonId) {
    final select = _db.select(_db.notes).join([
      leftOuterJoin(_db.lessons, _db.lessons.id.equalsExp(_db.notes.lessonId)),
      leftOuterJoin(_db.courses, _db.courses.id.equalsExp(_db.lessons.courseId)),
    ])
      ..where(_db.notes.lessonId.equals(lessonId))
      ..orderBy([
        OrderingTerm.asc(_db.notes.atSeconds),
        OrderingTerm.asc(_db.notes.createdAt),
      ]);

    return _mapNotes(select.watch());
  }

  Stream<List<NoteListItem>> _mapNotes(Stream<List<TypedResult>> rowsStream) {
    return combineLatest2(
      rowsStream,
      _db.watchOutstandingKeys(),
      (rows, pendingKeys) {
        return rows.map((row) {
          final note = row.readTable(_db.notes);
          return NoteListItem(
            note: note,
            lesson: row.readTableOrNull(_db.lessons),
            course: row.readTableOrNull(_db.courses),
            pending: pendingKeys.contains('note:${note.id}'),
          );
        }).toList(growable: false);
      },
    );
  }

  Future<NoteRow> saveNote({
    String? id,
    required String lessonId,
    required String body,
    int? atSeconds,
  }) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('A note cannot be empty.');
    }
    final now = DateTime.now().toUtc();
    late NoteRow result;

    await _db.transaction(() async {
      final existing = id == null
          ? null
          : await (_db.select(_db.notes)..where((t) => t.id.equals(id))).getSingleOrNull();

      if (existing == null) {
        final noteId = id ?? _uuid.v4();
        result = NoteRow(
          id: noteId,
          lessonId: lessonId,
          body: trimmed,
          atSeconds: atSeconds,
          rev: 0,
          createdAt: now,
          updatedAt: now,
        );
        await _db.into(_db.notes).insert(result);
        await _db.enqueueMutation(
          mutationId: _uuid.v4(),
          type: 'note.upsert',
          entity: 'note',
          entityKey: noteId,
          data: {
            'id': noteId,
            'lessonId': lessonId,
            'body': trimmed,
            'atSeconds': atSeconds,
          },
          rollback: null,
          coalesce: true,
        );
      } else {
        result = existing.copyWith(body: trimmed, atSeconds: Value(atSeconds), updatedAt: now);
        await (_db.update(_db.notes)..where((t) => t.id.equals(existing.id))).write(
          NotesCompanion(
            body: Value(trimmed),
            atSeconds: Value(atSeconds),
            updatedAt: Value(now),
          ),
        );
        await _db.enqueueMutation(
          mutationId: _uuid.v4(),
          type: 'note.upsert',
          entity: 'note',
          entityKey: existing.id,
          data: {
            'id': existing.id,
            'lessonId': existing.lessonId,
            'body': trimmed,
            'atSeconds': atSeconds,
          },
          baseRev: existing.rev > 0 ? existing.rev : null,
          rollback: noteRowToApiJson(existing),
          coalesce: true,
        );
      }
    });

    _scheduler.scheduleSync();
    return result;
  }

  Future<void> deleteNote(NoteRow note) async {
    final outstanding = await _db.outstandingMutations('note', note.id);
    final isSending = outstanding.any((m) => m.status == 'sending');
    final pendingUpserts = outstanding.where((m) => m.type == 'note.upsert').toList();
    final isLocalOnly = note.rev == 0 &&
        !isSending &&
        pendingUpserts.any((m) => m.baseRev == null);

    Map<String, dynamic> rollback = noteRowToApiJson(note);
    if (note.rev > 0 && pendingUpserts.isNotEmpty) {
      final snapshot = pendingUpserts.last.rollbackPayload;
      if (snapshot != null) {
        try {
          final decoded = jsonDecode(snapshot);
          if (decoded is Map) rollback = Map<String, dynamic>.from(decoded);
        } catch (_) {
        }
      }
    }

    await _db.transaction(() async {
      await (_db.delete(_db.notes)..where((t) => t.id.equals(note.id))).go();

      if (isLocalOnly) {
        await _db.removeOutstandingFor('note', note.id);
        return;
      }

      await _db.removeOutstandingFor('note', note.id, types: ['note.upsert']);
      await _db.enqueueMutation(
        mutationId: _uuid.v4(),
        type: 'note.delete',
        entity: 'note',
        entityKey: note.id,
        data: {'id': note.id},
        baseRev: note.rev > 0 ? note.rev : null,
        rollback: rollback,
      );
    });

    if (!isLocalOnly) _scheduler.scheduleSync();
  }
}
