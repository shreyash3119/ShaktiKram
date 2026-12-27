import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/skills/engine/skills_engine.dart';
import 'package:shaktikram/features/skills/presentation/skill_assets.dart';
import 'package:shaktikram/features/skills/presentation/skills_format.dart';

void main() {
  const keys = [
    'strict_bar_muscle_up',
    'l_sit',
    'freestanding_handstand',
    'handstand_push_up',
    'full_planche',
    'front_lever',
    'dragon_flag',
    'pistol_squat',
  ];

  test('every skill resolves to an icon and an illustration that are bundled', () {
    for (final k in keys) {
      final icon = SkillAssets.icon(k);
      final art = SkillAssets.illustration(k);
      expect(icon, isNotNull, reason: k);
      expect(art, isNotNull, reason: k);
      expect(File(icon!).existsSync(), isTrue, reason: icon);
      expect(File(art!).existsSync(), isTrue, reason: art);
    }
  });

  test('an unknown skill has no artwork', () {
    expect(SkillAssets.icon('not_a_skill'), isNull);
    expect(SkillAssets.illustration('not_a_skill'), isNull);
  });

  test('both asset folders are registered', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('assets/skills/icons/'));
    expect(pubspec, contains('assets/skills/illustrations/'));
  });

  test('prescriptions read as holds or repetitions, never mixed', () {
    expect(prescriptionSummary(Prescription(sets: 3, holdS: [10, 20])), '3 sets \u00d7 10\u201320 seconds');
    expect(prescriptionSummary(Prescription(sets: 3, reps: [8, 8], perSide: true)), '3 sets \u00d7 8 reps per side');
    expect(prescriptionSummary(Prescription(sets: 1)), '1 set');
    expect(prescriptionAmount(Prescription(sets: 3, holdS: [10, 20])), '10\u201320 s');
    expect(prescriptionAmount(Prescription(sets: 3, reps: [8, 12])), '8\u201312');
    expect(prescriptionAmount(Prescription(sets: 3)), isNull);
  });
}
