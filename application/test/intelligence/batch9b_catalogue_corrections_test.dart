import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/db/sync_models.dart';
import 'package:shaktikram/core/sync/server_capabilities.dart';
import 'package:shaktikram/features/intelligence/insights/intelligence_feature_flags.dart';
import 'package:shaktikram/features/training/data/training_providers.dart';

import '../support/fakes.dart';

void main() {
  test(
    'Batch 9B approved catalogue corrections preserve IDs, type_confirmed_at, ex_0003, ex_0129, and history',
    () async {
      final h = Harness.ready();
      final store = h.local;
      await store.applyPulled(const <PulledRow>[
        // Equipment
        PulledRow(
          entity: 'equipment',
          rev: 1,
          record: <String, dynamic>{'id': 'eq-leg-ext', 'key': 'leg_extension_machine', 'label': 'Leg extension machine'},
        ),
        PulledRow(
          entity: 'equipment',
          rev: 2,
          record: <String, dynamic>{'id': 'eq-leg-curl', 'key': 'leg_curl_machine', 'label': 'Leg curl machine'},
        ),
        PulledRow(
          entity: 'equipment',
          rev: 3,
          record: <String, dynamic>{'id': 'eq-db', 'key': 'dumbbell', 'label': 'Dumbbell'},
        ),
        // Muscles
        PulledRow(
          entity: 'muscles',
          rev: 4,
          record: <String, dynamic>{'id': 'm-ham', 'key': 'hamstrings', 'group_key': 'legs', 'label': 'Hamstrings'},
        ),
        PulledRow(
          entity: 'muscles',
          rev: 5,
          record: <String, dynamic>{'id': 'm-abs', 'key': 'lower_abs', 'group_key': 'core', 'label': 'Lower abs'},
        ),
        PulledRow(
          entity: 'muscles',
          rev: 6,
          record: <String, dynamic>{'id': 'm-sdelt', 'key': 'side_delts', 'group_key': 'shoulders', 'label': 'Side delts'},
        ),
        PulledRow(
          entity: 'muscles',
          rev: 7,
          record: <String, dynamic>{'id': 'm-fdelt', 'key': 'front_delts', 'group_key': 'shoulders', 'label': 'Front delts'},
        ),
        PulledRow(
          entity: 'muscles',
          rev: 8,
          record: <String, dynamic>{'id': 'm-utrap', 'key': 'upper_traps', 'group_key': 'back', 'label': 'Upper traps'},
        ),
        PulledRow(
          entity: 'muscles',
          rev: 9,
          record: <String, dynamic>{'id': 'm-mtrap', 'key': 'middle_traps', 'group_key': 'back', 'label': 'Middle traps'},
        ),
        PulledRow(
          entity: 'muscles',
          rev: 10,
          record: <String, dynamic>{'id': 'm-lats', 'key': 'lats', 'group_key': 'back', 'label': 'Lats'},
        ),
        PulledRow(
          entity: 'muscles',
          rev: 11,
          record: <String, dynamic>{'id': 'm-rhomb', 'key': 'rhomboids', 'group_key': 'back', 'label': 'Rhomboids'},
        ),
        // Exercises (ex_0008, ex_0007, ex_0009, unchanged ex_0003 & ex_0129)
        PulledRow(
          entity: 'exercises',
          rev: 12,
          record: <String, dynamic>{
            'id': 'ex_0008',
            'name': 'Machine Hamstring curl',
            'category': 'isolation',
            'equipment_id': 'eq-leg-ext',
            'exercise_type': 'weighted',
            'type_confirmed_at': '2026-12-20T10:00:00.000Z',
          },
        ),
        PulledRow(
          entity: 'exercises',
          rev: 13,
          record: <String, dynamic>{
            'id': 'ex_0007',
            'name': 'Dumbbell lateral raise',
            'category': null,
            'equipment_id': 'eq-db',
            'exercise_type': 'weighted',
            'type_confirmed_at': '2026-12-20T10:00:00.000Z',
          },
        ),
        PulledRow(
          entity: 'exercises',
          rev: 14,
          record: <String, dynamic>{
            'id': 'ex_0009',
            'name': 'Dumbell shrugs',
            'category': 'isolation',
            'equipment_id': null,
            'exercise_type': 'weighted',
            'type_confirmed_at': null,
          },
        ),
        PulledRow(
          entity: 'exercises',
          rev: 15,
          record: <String, dynamic>{
            'id': 'ex_0003',
            'name': 'Barbell bent over rows',
            'category': 'compound',
            'equipment_id': null,
            'exercise_type': 'weighted',
          },
        ),
        PulledRow(
          entity: 'exercises',
          rev: 16,
          record: <String, dynamic>{
            'id': 'ex_0129',
            'name': 'Dumbbell shrug',
            'category': 'isolation',
            'equipment_id': 'eq-db',
            'exercise_type': 'weighted',
          },
        ),
        // Active muscle links
        PulledRow(entity: 'exercise_muscles', rev: 17, record: <String, dynamic>{'id': 'em-8-1', 'exercise_id': 'ex_0008', 'muscle_id': 'm-ham', 'role': 'primary'}),
        PulledRow(entity: 'exercise_muscles', rev: 18, record: <String, dynamic>{'id': 'em-8-2', 'exercise_id': 'ex_0008', 'muscle_id': 'm-abs', 'role': 'secondary'}),
        PulledRow(entity: 'exercise_muscles', rev: 19, record: <String, dynamic>{'id': 'em-7-1', 'exercise_id': 'ex_0007', 'muscle_id': 'm-sdelt', 'role': 'primary'}),
        PulledRow(entity: 'exercise_muscles', rev: 20, record: <String, dynamic>{'id': 'em-7-2', 'exercise_id': 'ex_0007', 'muscle_id': 'm-fdelt', 'role': 'secondary'}),
        PulledRow(entity: 'exercise_muscles', rev: 21, record: <String, dynamic>{'id': 'em-9-1', 'exercise_id': 'ex_0009', 'muscle_id': 'm-utrap', 'role': 'primary'}),
        PulledRow(entity: 'exercise_muscles', rev: 22, record: <String, dynamic>{'id': 'em-9-2', 'exercise_id': 'ex_0009', 'muscle_id': 'm-mtrap', 'role': 'primary'}),
        PulledRow(entity: 'exercise_muscles', rev: 23, record: <String, dynamic>{'id': 'em-3-1', 'exercise_id': 'ex_0003', 'muscle_id': 'm-mtrap', 'role': 'primary'}),
        PulledRow(entity: 'exercise_muscles', rev: 24, record: <String, dynamic>{'id': 'em-3-2', 'exercise_id': 'ex_0003', 'muscle_id': 'm-lats', 'role': 'primary'}),
        PulledRow(entity: 'exercise_muscles', rev: 25, record: <String, dynamic>{'id': 'em-3-3', 'exercise_id': 'ex_0003', 'muscle_id': 'm-rhomb', 'role': 'primary'}),
        // Historical PR referencing ex_0008
        PulledRow(
          entity: 'personal_records',
          rev: 26,
          record: <String, dynamic>{'id': 'pr-1', 'exercise_id': 'ex_0008', 'kind': 'max_weight', 'value': 60},
        ),
      ], 26);

      final container = ProviderContainer(overrides: h.overrides);
      addTearDown(container.dispose);
      final svc = container.read(trainingManagementServiceProvider);

      // Correction A: ex_0008 (metadata + remove lower_abs secondary; keep hamstrings primary)
      await svc.updateExercise(
        'ex_0008',
        name: 'Machine Hamstring curl',
        category: 'isolation',
        equipmentId: 'eq-leg-curl',
        primaryMuscleIds: const <String>['m-ham'],
        secondaryMuscleIds: const <String>[],
      );

      // Correction B: ex_0007 (category = isolation; keep both muscle links)
      await svc.updateExercise(
        'ex_0007',
        name: 'Dumbbell lateral raise',
        category: 'isolation',
        equipmentId: 'eq-db',
        primaryMuscleIds: const <String>['m-sdelt'],
        secondaryMuscleIds: const <String>['m-fdelt'],
      );

      // Correction C: ex_0009 (rename + dumbbell equipment; keep both primaries; never merge ex_0129)
      await svc.updateExercise(
        'ex_0009',
        name: 'Dumbbell shrugs',
        category: 'isolation',
        equipmentId: 'eq-db',
        primaryMuscleIds: const <String>['m-utrap', 'm-mtrap'],
      );

      // Verify exact post-update local records & soft-deleted link
      final ex8 = (await store.get('exercises', 'ex_0008'))!;
      expect(ex8['equipment_id'], 'eq-leg-curl');
      expect(ex8['type_confirmed_at'], '2026-12-20T10:00:00.000Z');
      final em8 = await store.listByRef('exercise_muscles', 'exercise_id', 'ex_0008');
      expect(em8.map((r) => r['muscle_id']), const <String>['m-ham']);
      final em8All = await store.listByRef('exercise_muscles', 'exercise_id', 'ex_0008', includeDeleted: true);
      expect(em8All.where((r) => r['muscle_id'] == 'm-abs').single['deleted_at'], isNotNull);

      final ex7 = (await store.get('exercises', 'ex_0007'))!;
      expect(ex7['category'], 'isolation');
      expect(ex7['type_confirmed_at'], '2026-12-20T10:00:00.000Z');
      expect((await store.listByRef('exercise_muscles', 'exercise_id', 'ex_0007')).length, 2);

      final ex9 = (await store.get('exercises', 'ex_0009'))!;
      expect(ex9['name'], 'Dumbbell shrugs');
      expect(ex9['equipment_id'], 'eq-db');
      expect(ex9['type_confirmed_at'], isNull);
      expect((await store.listByRef('exercise_muscles', 'exercise_id', 'ex_0009')).length, 2);

      // ex_0129 and ex_0003 remain separate and untouched
      expect((await store.get('exercises', 'ex_0129'))?['name'], 'Dumbbell shrug');
      expect((await store.listByRef('exercise_muscles', 'exercise_id', 'ex_0003')).length, 3);
      // Historical PR untouched
      expect((await store.get('personal_records', 'pr-1'))?['value'], 60);

      // Verify none of the metadata-only outbox ops carry type_confirmed_at
      final pending = await store.pendingOps();
      for (final op in pending.where((o) => o.entity == 'exercises')) {
        expect(op.payload.containsKey('type_confirmed_at'), isFalse);
        expect(op.payload.containsKey('exercise_type'), isFalse);
      }

      // Production defaults remain strictly off
      const flags = IntelligenceFeatureFlags.allInactive;
      expect(flags.shadowModeEnabled, isFalse);
      expect(flags.m1StrengthAnalytics, isFalse);
      expect(flags.m2DescriptiveWellness, isFalse);
      expect(flags.m3ExposureAnalytics, isFalse);
      expect(flags.m3Recommendations, isFalse);
      expect(flags.m4BodyMetrics, isFalse);
      expect(flags.m4RfmEstimates, isFalse);
      expect(ServerCapabilities.legacy.supportsTypeConfirmedAt, isFalse);
      expect(ServerCapabilities.legacy.supportsCheckinOccurredAt, isFalse);
    },
  );
}
