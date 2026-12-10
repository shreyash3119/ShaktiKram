import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/anatomy/muscle_mapping.dart';

void main() {
  final json =
      jsonDecode(File('assets/anatomy/muscles.json').readAsStringSync())
          as Map<String, dynamic>;
  final groups = {
    for (final g in json['groups'] as List) (g as Map)['id'] as String: g,
  };
  final subHeads = {
    for (final g in groups.values)
      for (final s in (g['subHeads'] as List)) (s as Map)['id'] as String: g['id'],
  };

  test('every mapped group and sub-head exists on the body map', () {
    for (final e in anatomyGroupByMuscle.entries) {
      expect(groups.containsKey(e.value), isTrue, reason: '${e.key} -> ${e.value}');
    }
    for (final e in anatomySubHeadsByMuscle.entries) {
      for (final s in e.value) {
        expect(subHeads[s], anatomyGroupByMuscle[e.key], reason: '${e.key} -> $s');
      }
    }
  });

  test('every app muscle except adductors has a place on the map', () {
    const appMuscles = [
      'upper_chest','middle_chest','lower_chest','front_delts','side_delts','rear_delts','upper_traps',
      'middle_traps','lower_traps','lats','rhomboids','spinal_erectors','biceps','brachialis',
      'triceps_long_head','triceps_lateral_head','triceps_medial_head','forearms','quadriceps','hamstrings',
      'glutes','calves','adductors','abductors','upper_abs','lower_abs','external_obliques','internal_obliques',
      'transverse_abdominis',
    ];
    for (final m in appMuscles) {
      expect(anatomyGroupFor(m) == null, m == 'adductors', reason: m);
    }
  });

  test('every mapped group has a default view', () {
    for (final g in anatomyGroupByMuscle.values) {
      expect(anatomyViewByGroup.containsKey(g), isTrue, reason: g);
    }
  });
}
