class SyncChange {
  const SyncChange({
    required this.entity,
    required this.id,
    required this.op,
    required this.record,
  });

  factory SyncChange.fromJson(Map<String, dynamic> json) {
    final rawRecord = json['record'];
    return SyncChange(
      entity: json['entity'] as String,
      id: json['id'] as String,
      op: json['op'] as String,
      record: rawRecord is Map ? Map<String, dynamic>.from(rawRecord) : null,
    );
  }

  final String entity;
  final String id;
  final String op;
  final Map<String, dynamic>? record;

  bool get isDelete => op == 'delete';
  bool get isUpsert => op == 'upsert';
}

class SyncPullResult {
  const SyncPullResult({
    required this.changes,
    required this.cursor,
    required this.hasMore,
  });

  factory SyncPullResult.fromJson(Map<String, dynamic> json) {
    final rawChanges = json['changes'];
    return SyncPullResult(
      changes: rawChanges is List
          ? rawChanges
              .whereType<Map>()
              .map((e) => SyncChange.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false)
          : const [],
      cursor: json['cursor'] as String,
      hasMore: json['hasMore'] as bool? ?? false,
    );
  }

  final List<SyncChange> changes;
  final String cursor;
  final bool hasMore;
}

class PushMutation {
  const PushMutation({
    required this.mutationId,
    required this.type,
    required this.data,
    this.baseRev,
  });

  final String mutationId;
  final String type;
  final int? baseRev;
  final Map<String, dynamic> data;

  Map<String, dynamic> toJson() => {
        'mutationId': mutationId,
        'type': type,
        if (baseRev != null) 'baseRev': baseRev,
        'data': data,
      };
}

class SyncMutationError {
  const SyncMutationError({required this.code, required this.message});

  factory SyncMutationError.fromJson(Map<String, dynamic> json) {
    return SyncMutationError(
      code: (json['code'] as String?) ?? 'UNKNOWN',
      message: (json['message'] as String?) ?? 'The change could not be saved.',
    );
  }

  final String code;
  final String message;
}

enum MutationResultStatus { applied, conflict, rejected }

class SyncPushResultItem {
  const SyncPushResultItem({
    required this.mutationId,
    required this.status,
    required this.duplicate,
    required this.record,
    required this.error,
  });

  factory SyncPushResultItem.fromJson(Map<String, dynamic> json) {
    final status = switch (json['status']) {
      'applied' => MutationResultStatus.applied,
      'conflict' => MutationResultStatus.conflict,
      'rejected' => MutationResultStatus.rejected,
      _ => MutationResultStatus.rejected,
    };
    final rawRecord = json['record'];
    final rawError = json['error'];
    return SyncPushResultItem(
      mutationId: json['mutationId'] as String,
      status: status,
      duplicate: json['duplicate'] as bool? ?? false,
      record: rawRecord is Map ? Map<String, dynamic>.from(rawRecord) : null,
      error: rawError is Map
          ? SyncMutationError.fromJson(Map<String, dynamic>.from(rawError))
          : null,
    );
  }

  final String mutationId;
  final MutationResultStatus status;
  final bool duplicate;
  final Map<String, dynamic>? record;
  final SyncMutationError? error;

  bool get isSuccess => status == MutationResultStatus.applied || duplicate;
}
