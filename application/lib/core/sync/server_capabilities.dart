/// Server schema capability flags for additive IT-09 columns.
///
/// The server's `pfs_check_payload_keys` rejects unknown column names with
/// `validation_failed`. Flags therefore default strictly to `false` until the
/// owner confirms the additive migration has been applied to the backend.
class ServerCapabilities {
  const ServerCapabilities({
    this.supportsTypeConfirmedAt = false,
    this.supportsCheckinOccurredAt = false,
  });

  /// Fail-safe default for unmigrated servers.
  static const ServerCapabilities legacy = ServerCapabilities();

  /// Opt-in capability preset for backends confirmed to have applied
  /// `20261224000100_intelligence_additive_columns.sql` (Batch 9B lowercase
  /// `supabase_db_shaktikram`). Never enabled globally by default.
  static const ServerCapabilities intelligenceAdditiveV1 = ServerCapabilities(
    supportsTypeConfirmedAt: true,
    supportsCheckinOccurredAt: true,
  );

  /// `exercises.type_confirmed_at` nullable column exists on the server.
  final bool supportsTypeConfirmedAt;

  /// `daily_checkins.occurred_at` and `daily_checkins.tz_offset_minutes`
  /// nullable columns exist on the server.
  final bool supportsCheckinOccurredAt;

  /// True when at least one additive IT-09 capability is enabled.
  bool get hasAnyAdditiveSupport =>
      supportsTypeConfirmedAt || supportsCheckinOccurredAt;

  /// Returns additive IT-09 fields present locally that are not yet confirmed
  /// in [serverData], limited to capabilities enabled on this instance.
  /// Returns an empty map when [serverData] is null or capabilities are off.
  Map<String, dynamic> unsentAdditivePatch(
    String entity,
    Map<String, dynamic> local,
    Map<String, dynamic>? serverData,
  ) {
    if (serverData == null) return const <String, dynamic>{};
    if (entity == 'exercises' && supportsTypeConfirmedAt) {
      final v = local['type_confirmed_at'];
      if (v != null && !serverData.containsKey('type_confirmed_at')) {
        return <String, dynamic>{'type_confirmed_at': v};
      }
      return const <String, dynamic>{};
    }
    if (entity == 'daily_checkins' && supportsCheckinOccurredAt) {
      final occurredAt = local['occurred_at'];
      final tzOffset = local['tz_offset_minutes'];
      final patch = <String, dynamic>{};
      if (occurredAt != null && !serverData.containsKey('occurred_at')) {
        patch['occurred_at'] = occurredAt;
      }
      if (tzOffset != null && !serverData.containsKey('tz_offset_minutes')) {
        patch['tz_offset_minutes'] = tzOffset;
      }
      return patch;
    }
    return const <String, dynamic>{};
  }

  /// Strips additive keys that the target server does not yet accept so
  /// outbound outbox payloads never fail `pfs_check_payload_keys`.
  Map<String, dynamic> gatePayload(
    String entity,
    Map<String, dynamic> payload,
  ) {
    if (entity == 'exercises' && !supportsTypeConfirmedAt) {
      return <String, dynamic>{
        for (final e in payload.entries)
          if (e.key != 'type_confirmed_at') e.key: e.value,
      };
    }
    if (entity == 'daily_checkins' && !supportsCheckinOccurredAt) {
      return <String, dynamic>{
        for (final e in payload.entries)
          if (e.key != 'occurred_at' && e.key != 'tz_offset_minutes')
            e.key: e.value,
      };
    }
    return payload;
  }
}
