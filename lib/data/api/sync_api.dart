import '../../core/config/app_config.dart';
import '../../core/network/api_client.dart';
import '../models/sync_models.dart';

class SyncApi {
  SyncApi(this._client);

  final ApiClient _client;

  Future<SyncPullResult> pull({String? cursor, int limit = AppConfig.syncPageSize}) async {
    final result = await _client.get(
      '/sync/pull',
      query: {'cursor': cursor, 'limit': limit},
    );
    final data = result.data;
    if (data is! Map) {
      throw StateError('Unexpected /sync/pull response');
    }
    return SyncPullResult.fromJson(Map<String, dynamic>.from(data));
  }

  Future<List<SyncPushResultItem>> push(List<PushMutation> mutations) async {
    final result = await _client.post(
      '/sync/push',
      data: {'mutations': mutations.map((m) => m.toJson()).toList(growable: false)},
    );
    final data = result.data;
    if (data is! Map || data['results'] is! List) {
      throw StateError('Unexpected /sync/push response');
    }
    return (data['results'] as List)
        .whereType<Map>()
        .map((e) => SyncPushResultItem.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }
}
