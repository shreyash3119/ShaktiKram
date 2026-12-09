import 'package:supabase_flutter/supabase_flutter.dart';

import '../db/sync_models.dart';
import 'backend_error.dart';
import 'backend_gateway.dart';

/// Supabase RPC implementation of [BackendGateway].
class SupabaseBackendGateway implements BackendGateway {
  SupabaseBackendGateway(this._client);

  final SupabaseClient _client;

  /// Calls an RPC and returns the `data` part of the response envelope.
  ///
  /// Without a saved sign-in nothing is sent (the client would fall back to the public key). When the server refuses
  /// the token the session is renewed once and the call is repeated once; if that fails the refusal is reported.
  Future<dynamic> _rpc(String function, [Map<String, dynamic>? params]) async {
    if (_client.auth.currentSession == null) {
      throw const BackendError('unauthorized', 'sign in first: no saved sign-in on this phone');
    }
    for (var attempt = 0; ; attempt++) {
      try {
        final response = await _client.rpc(function, params: params);
        if (response is Map && response.containsKey('data')) {
          return response['data'];
        }
        return response;
      } on PostgrestException catch (e) {
        final error = BackendError.fromRaw(httpCode: e.code, message: e.message);
        if (attempt == 0 && error.isAuthRejected && await _renewSession()) continue;
        throw error;
      } on AuthException catch (e) {
        throw BackendError('unauthorized', e.message);
      } catch (_) {
        throw const BackendError.unreachable();
      }
    }
  }

  /// Asks the server for a new access token. False when that did not work (offline or the refresh token was refused);
  /// the saved session is left as it is either way, so local data and the sign-in are never discarded here.
  Future<bool> _renewSession() async {
    try {
      final r = await _client.auth.refreshSession();
      return r.session != null;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> claimOwner() async {
    await _rpc('api_claim_owner');
  }

  @override
  Future<DeviceRecord> registerDevice({
    required String id,
    required String label,
    required String platform,
  }) async {
    final data = await _rpc('api_register_device', {
      'p_device_id': id,
      'p_label': label,
      'p_platform': platform,
    });
    return DeviceRecord.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<DeviceRecord>> listDevices() async {
    final data = await _rpc('api_list_devices');
    return (data as List)
        .map((e) => DeviceRecord.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<DeviceRecord> revokeDevice(String id) async {
    final data = await _rpc('api_revoke_device', {'p_device_id': id});
    return DeviceRecord.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<List<OpResult>> applyOperations({
    required String deviceId,
    required String requestId,
    required List<OutboxOp> operations,
  }) async {
    final data = await _rpc('api_apply_operations', {
      'p_device_id': deviceId,
      'p_request_id': requestId,
      'p_operations': [for (final op in operations) op.toWire()],
    });
    final results = (data as Map)['results'] as List;
    return [
      for (final r in results)
        OpResult.fromJson(Map<String, dynamic>.from(r as Map)),
    ];
  }

  @override
  Future<PullPage> pullChanges({
    required String deviceId,
    required int sinceRev,
    int limit = 200,
  }) async {
    final data = await _rpc('api_pull_changes', {
      'p_device_id': deviceId,
      'p_since_rev': sinceRev,
      'p_limit': limit,
    });
    return PullPage.fromJson(Map<String, dynamic>.from(data as Map));
  }

  @override
  Future<Object?> callInsight(
    String function, {
    Map<String, dynamic>? params,
  }) => _rpc(function, params);

  @override
  Future<List<Map<String, dynamic>>> readView(
    String view, {
    Map<String, Object>? equals,
    String? orderBy,
    bool descending = false,
    int? limit,
  }) async {
    try {
      var query = _client.from(view).select();
      for (final e in (equals ?? const <String, Object>{}).entries) {
        query = query.eq(e.key, e.value);
      }
      PostgrestTransformBuilder<List<Map<String, dynamic>>> shaped = query;
      if (orderBy != null) {
        shaped = shaped.order(orderBy, ascending: !descending);
      }
      if (limit != null) shaped = shaped.limit(limit);
      final rows = await shaped;
      return [for (final r in rows) Map<String, dynamic>.from(r)];
    } on PostgrestException catch (e) {
      throw BackendError.fromRaw(httpCode: e.code, message: e.message);
    } on AuthException catch (e) {
      throw BackendError('unauthorized', e.message);
    } catch (_) {
      throw const BackendError.unreachable();
    }
  }
}
