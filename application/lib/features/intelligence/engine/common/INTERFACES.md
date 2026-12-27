# Shared engine interfaces (IT-03a R1)

**Implementation-finalized, runtime-unverified.** Prefix each import below with `package:shaktikram/features/intelligence/engine/`. Callers provide all inputs, asset bytes and calculation times.

## Normalized inputs and profile selection

`common/normalized_inputs.dart` exports these constructors. Each exposes `Map<String, Object?> toJson()`. Unknown measurements are nullable. For muscle context, null means unknown and an empty list means known empty. Unconfirmed exercise types yield `ExerciseKind.unknown`.

```dart
SetInput({required String setId, required String sessionId, required String sessionExerciseId, required String
    exerciseId, required LocalDate sessionDate, required int setOrder, required bool isWarmup, double?
    weightKg, int? reps, int? durationSeconds, DateTime? recordedAtUtc})
ExerciseInput({required String exerciseId, required bool typeConfirmed, ExerciseKind? declaredType, String?
    equipmentType})
BodyMeasurementInput({required String measurementId, required String type, required LocalDate localDate,
    double? value, String? unitProvenance, DateTime? observedAtUtc, String? source, String? method})
ProfileInput({required String versionId, required DateTime effectiveFromUtc, DateTime? effectiveToUtc, double?
    heightCm, LocalDate? dateOfBirth, SexCode? sex, double? bodyWeightKg})
CheckinInput({required LocalDate localDate, DateTime? occurredAtUtc, int? tzOffsetMinutes, int? energy, int?
    sleepQuality, int? soreness, int? fatigue, int? motivation, int? stress, bool? painFlag})
MuscleMapLink({required String exerciseId, required String regionId, required MuscleRole role, required bool
    noBodyMapShape})
MuscleRatingInput({required String regionId, int? level, DateTime? ratedAtUtc})
MuscleTargetInput({required String regionId, double? targetDirectSetsPerWeek, String? mode})
InterruptionEvent({required String eventId, required String eventType, required String affectedRegionId,
    required LocalDate startDate, LocalDate? endDate})
MuscleContextInput({List<MuscleMapLink>? links, List<MuscleRatingInput>? ratings, List<MuscleTargetInput>?
    targets, List<InterruptionEvent>? events, List<LocalDate>? confirmedRestDates})
```

Use `ProfileInput? selectProfileVersion(Iterable<ProfileInput> versions, DateTime instantUtc)` at the observation instant. Validity includes the start and excludes the end. Overlaps resolve by latest eligible start, then lexicographically greatest version ID. For day-resolution observations (no instant), use `ProfileInput? selectProfileVersionForDay(Iterable<ProfileInput> versions, LocalDate day, {required int tzOffsetMinutes})` (version in force at 00:00 local). Read height and sex from the selected row and call its `int? ageOn(LocalDate observationDate)` with the observation's local date. Missing version or DOB yields no age. A date-only record supplies no observation instant.

## Causality and hashing

Import `common/local_date.dart` for `LocalDate` and `common/causal_window.dart` for these interfaces.

```dart
AsOf({required DateTime instantUtc, required LocalDate localDate})
ObservationStamp({required LocalDate localDate, DateTime? occurredAtUtc})
ObservationStamp.historicalCheckin(LocalDate localDate)
bool isObservedBy(ObservationStamp stamp, AsOf asOf, [DayResolutionPolicy policy = const PriorDaysOnlyPolicy()])
List<T> causalFilter<T extends Observed>(Iterable<T> items, {required AsOf asOf,
    DayResolutionPolicy dayResolutionPolicy = const PriorDaysOnlyPolicy(), HistoryWindow? window})
HistoryWindow.endingAt(LocalDate end, {required int inclusiveDays})
```

Use the normalized row's `observation` stamp. Timestamped rows qualify through the as-of instant inclusive. Historical check-ins require a strictly later local day even under `ThroughAsOfDatePolicy`. Other day-resolution rows use the caller's policy. Windows include both local-date boundaries. Check-ins preserve the stored date and offset. Historical timestamps and offsets stay null.

`common/canonical_json.dart` exports `String canonicalJson(Object? value)` and `String computeInputsHash({required String methodId, required String methodVersion, required String configVersion, required Object? inputs})`. SHA-256 covers UTF-8 canonical JSON containing `hash_format` (`skx_inputs_v1`), `method_id`, `method_version`, `config_version` and `inputs`. Object keys sort by code unit, integral doubles serialize as integers and non-finite values throw `ArgumentError`. List order is significant. For sets, `common/set_ordering.dart` exports `Map<String, int> sequentialSetOrders(Iterable<SetOrderRow> rows)`. Sync status belongs in provenance.

## Result construction and serialization

Import `common/analytic_result.dart` for these constructors and `common/analytic_enums.dart` for their wire enums.

```dart
DeploymentFlags({required bool implemented, required bool eligible, required bool licenceOk, required bool
    active})
Provenance({String? inputsHash, int? pendingChanges, DateTime? lastFullSync, String? artifactSha256, bool?
    syncIncomplete, Map<String, int> sourceCounts = const <String, int>{}, String? firstObservationDate,
    String? lastObservationDate})
AnalyticResult({required String modelId, required String outputId, required String methodId, required String
    methodVersion, required String configVersion, required OutputClass outputClass, required
    ScientificEligibility scientificEligibility, required AvailabilityStatus availabilityStatus, required
    DeploymentFlags deploymentFlags, required DateTime calculatedAtUtc, required Provenance provenance,
    String? evidenceTier, bool recommendationEligible = false, Object? value, String? unit, Map<String,
    Object?>? uncertainty, String? historyWindow, Map<String, Object?>? dataSufficiency, DateTime?
    observationTimestamp, List<String> reasonCodes = const <String>[], List<String> restrictionCodes = const
    <String>[], List<String> disclosureIds = const <String>[]})
```

`Map<String, Object?> AnalyticResult.toJson()` emits all R2 fields with explicit nulls and UTC timestamps. `AnalyticResult.fromJson(Object? json)` reads them and ignores unknown keys. Malformed typed fields raise `FormatException`. Construction rejects unsafe or non-finite JSON with `ArgumentError`. Provenance retains `inputs_hash`, `pending_changes`, `last_full_sync` and `artifact_sha256` alongside its additive fields.

**IT-07:** Store the selected rule in the result's object-valued `value` under `primary_rule_id`. Carry independent annotations in the envelope's `reason_codes`. The R3 break fixture retains `R2_DATA_SUFFICIENCY` as primary and includes `BREAK_CONTEXT_ACTIVE` in reasons. R3 requires no standalone primary ID.

## Registry and configuration

| Import | Public entry points |
|---|---|
| `config/method_registry.dart` | `MethodRegistry.fromJson(Object? json)`, `ConfigResult<MethodRegistry> MethodRegistry.parse(String text)`, `RegistryOutput? find(String modelId, String outputId)`, `Iterable<RegistryOutput> forModel(String modelId)` |
| `config/restriction_config.dart`, `config/disclosure_registry.dart` | Each type has `fromJson(Object? json)` and static `ConfigResult<T> parse(String text)` for its own type. Lookups are `RestrictionGate? gate(String gateId)` and `String? textFor(String id)`. |
| `config/intelligence_config.dart` | `ConfigResult<IntelligenceConfig> IntelligenceConfig.parse({required String registryJson, required String restrictionsJson, required String disclosuresJson})`, `List<String> crossReferenceProblems()` |
| `config/config_result.dart`, `config/tolerance_spec.dart` | `ConfigResult<T>` exposes `bool ok`, `T? value`, `String? error`. `ToleranceSpec.fromJson(Object? json, {String path = 'tolerance'})` parses exact, absolute or combined tolerances. |

Registry v1.1 reads every row by its exact model and output IDs. Additive IDs and the grouped compatibility entry are independently addressable. `List<String> RegistryOutput.groupedAliasFor` lists the explicit IDs in registry order. An invalid entry or duplicate key fails the v1.1 parse. Legacy v1.0 exposes unsupported rows in `skipped`.

```dart
AnalyticResult newResult({required AvailabilityStatus availability, required DateTime calculatedAtUtc, required Provenance
    provenance, Object? value, String? unit, Map<String, Object?>? uncertaintyOverride, String? historyWindow,
    Map<String, Object?>? dataSufficiency, DateTime? observationTimestamp, List<String> reasonCodesOut = const
    <String>[], List<String>? disclosureIdsOut})
```

`RegistryOutput.newResult` copies deployment flags, scientific eligibility, recommendation eligibility and restriction codes independently. All four deployment booleans retain their registered values. Callers use `bool allows(AvailabilityStatus status)` for scientific outcomes.

## Artifact integrity

`common/artifact_integrity.dart` accepts bytes supplied by the data layer.

```dart
String sha256Hex(List<int> bytes)
ArtifactCheck verifyArtifactBytes(Uint8List bytes, String expectedSha256)
ArtifactJsonResult verifyAndDecodeJsonArtifact(Uint8List bytes, {required String expectedSha256})
ArtifactNumber requireFiniteNumberAt(Map<String, Object?> json, List<String> path)
```

On failure, use the registry factory (or `AnalyticResult.unavailable`, where `reasonCodes` defaults to empty and optional `dataSufficiency` accepts diagnostics) with `availability: AvailabilityStatus.unavailable` and null value. `ArtifactFailure.reasonCode` / `.registeredReasonCode` returns `'ARTIFACT_CHECKSUM_MISMATCH'` only for a checksum mismatch; `.registeredReasonCodes` wraps it (empty otherwise). `.diagnosticCode` returns the lowercase diagnostic (never written to `reason_codes`), and `.dataSufficiency` returns `{'artifact_diagnostic': diagnosticCode}`. `ARTIFACT_MALFORMED` and `ARTIFACT_INVALID_VALUE` are NOT registered.
