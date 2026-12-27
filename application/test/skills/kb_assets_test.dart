import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/skills/engine/skills_engine.dart';

String get _root => Platform.environment['SKX_REPO_ROOT'] ?? Directory.current.parent.path;

Map<String, dynamic> _readJson(String path) =>
    Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map);

KnowledgeBase _loadKb(String root) {
  final assets = '$root/application/assets/skills';
  final names = Directory('$assets/skills')
      .listSync()
      .whereType<File>()
      .map((f) => f.path.split(Platform.pathSeparator).last)
      .where((n) => n.endsWith('.json'))
      .toList()
    ..sort();
  return buildKnowledgeBase(
    skillJson: [for (final n in names) _readJson('$assets/skills/$n')],
    exercisesJson: _readJson('$assets/exercises.json'),
    metricContractJson: _readJson('$assets/rules/metric_contract.json'),
    inferenceRulesJson: _readJson('$assets/rules/inference_rules.json'),
    recommendationRulesJson: _readJson('$assets/rules/recommendation_rules.json'),
  );
}

void main() {
  test('C2.2 knowledge base loads all 8 skills with zero synthetic keys', () {
    final kb = _loadKb(_root);
    expect(kb.skills.keys, containsAll([
      'dragon_flag',
      'freestanding_handstand',
      'front_lever',
      'full_planche',
      'handstand_push_up',
      'l_sit',
      'pistol_squat',
      'strict_bar_muscle_up',
    ]));
    expect(kb.skills, hasLength(8));
    expect(kb.exercises.length, 79);
    for (final s in kb.skills.values) {
      expect(s.status, isNot('synthetic_test'));
      expect(s.key.startsWith('synth'), isFalse);
      expect(s.kbVersion, '0.4.0-pilot');
    }
    for (final k in kb.exercises.keys) {
      expect(k.startsWith('_'), isFalse);
      expect(k.startsWith('synth'), isFalse);
    }
    expect(validateKnowledgeBase(kb), isEmpty);
  });
}
