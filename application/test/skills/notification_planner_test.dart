import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/skills/engine/skills_engine.dart';

import 'support/vector_runner.dart';

void main() {
  final root =
      Platform.environment['SKX_REPO_ROOT'] ?? Directory.current.parent.path;
  final skill = loadProductionKb(root).skills.values.firstWhere(
    (s) => s.maintenance != null && s.stages.length >= 3,
  );
  Assessment snapshot({
    String milestone = 'current',
    bool mastered = false,
    List<String> stages = const [],
  }) => Assessment(
    skillKey: skill.key,
    kbVersion: skill.kbVersion,
    estimatedStageKey: skill.stages.last.key,
    confidence: 'low',
    placementBasis: 'current_evidence',
    stageSkips: [],
    stages: [
      for (final (i, status) in stages.indexed)
        StageResult(
          key: skill.stages[i].key,
          status: status,
          basis:
              status == 'unverified'
                  ? 'implied_by_higher_stage'
                  : status == 'attested'
                  ? 'self_attested_complete'
                  : 'logged_complete',
          checkpoints: [],
        ),
    ],
    mastered: mastered,
    highestVerifiedStageKey: null,
    highestAttestedStageKey: null,
    highestHistoricalStageKey: null,
    highestHistoricalEngagedStageKey: null,
    historicalExceedsCurrent: false,
    milestones: {
      for (final k in ['first_achievement', 'proficiency'])
        k: MilestoneState(state: milestone),
      'mastery': MilestoneState(
        state:
            mastered
                ? 'current'
                : milestone == 'historical_only'
                ? 'historical_only'
                : 'not_reached',
      ),
    },
    readiness: [],
    ignoredEvidence: [],
  );
  List<PlannedSkillMilestoneEvent> plan({
    Assessment? current,
    Assessment? baseline,
    Set<String> seen = const {},
    bool resume = false,
    String activation = 'a',
    String? last,
    String date = '2026-01-01',
  }) => planMilestoneEvents(
    activationId: activation,
    skill: skill,
    current: current ?? snapshot(),
    baseline: baseline,
    existingEventIds: seen,
    asOf: date,
    activationStartedOn: '2026-01-01',
    lastMaintenanceLogDate: last,
    isResume: resume,
  );

  test('event UUID is stable and notification IDs use the skills range', () {
    final uuid = RegExp(
      r'^[a-f0-9]{8}-[a-f0-9]{4}-5[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
    );
    for (var i = 0; i < 1000; i++) {
      String eventId() => milestoneEventId(
        activationId: 'a',
        kind: 'stage_reached',
        key: 'stage$i',
      );
      expect(eventId(), matches(uuid));
      expect(eventId(), eventId());
      expect(milestoneNotificationId(eventId()), inInclusiveRange(8000, 8999));
    }
  });

  for (final state in ['current', 'historical_only']) {
    test('baseline $state writes silent milestone events', () {
      final events = plan(
        current: snapshot(mastered: true, stages: ['verified']),
        baseline: snapshot(
          milestone: state,
          mastered: state == 'current',
          stages: ['attested'],
        ),
      );
      expect(events.length, 4);
      for (final e in events) {
        expect(e.silent, isTrue);
        expect(e.shouldNotify, isFalse);
        expect(e.payload['silent'], isTrue);
      }
    });
  }
  test('resume silently records new events', () {
    final events = plan(resume: true);
    expect(events.length, 2);
    for (final e in events) {
      expect(e.payload['silent'], isTrue);
      expect(e.shouldNotify, isFalse);
    }
  });
  test(
    'only completed stages emit and first achievement has distinct copy',
    () {
      final events = plan(
        current: snapshot(stages: ['unverified', 'attested', 'verified']),
      );
      final stages =
          events
              .where((e) => e.kind == SkillMilestoneKind.stageReached)
              .toList();
      expect(stages.map((e) => e.stageKey), [
        skill.stages[1].key,
        skill.stages[2].key,
      ]);
      expect(stages.first.body, contains('self-confirmed'));
      expect(stages.last.body, contains('verified'));
      expect(events.any((e) => e.kind == SkillMilestoneKind.mastery), isFalse);
      final first = events.singleWhere(
        (e) => e.kind == SkillMilestoneKind.firstAchievement,
      );
      expect(
        '${first.title} ${first.body}'.toLowerCase(),
        isNot(contains('master')),
      );
      expect(first.shouldNotify, isTrue);
      expect(first.payload, containsPair('route', 'skills'));
    },
  );
  test(
    'restored evidence cannot duplicate events, restart has fresh identity',
    () {
      final seen = plan().map((e) => e.eventId).toSet();
      expect(
        plan(current: snapshot(milestone: 'not_reached'), seen: seen),
        isEmpty,
      );
      expect(plan(seen: seen), isEmpty);
      final fresh = plan(seen: seen, activation: 'b');
      expect(fresh.length, 2);
      expect(
        fresh.every((e) => e.shouldNotify && !seen.contains(e.eventId)),
        isTrue,
      );
    },
  );
  test(
    'maintenance lapses use the last qualifying date as episode identity',
    () {
      const start = '2026-01-01';
      final limit = skill.policy.maintenanceStaleDays;
      final seen = plan().map((e) => e.eventId).toSet();
      expect(plan(date: shiftDate(start, limit), seen: seen), isEmpty);
      final first = plan(date: shiftDate(start, limit + 1), seen: seen).single;
      expect(first.kind, SkillMilestoneKind.maintenanceLapse);
      expect(first.key, start);
      expect(first.shouldNotify, isTrue);
      seen.add(first.eventId);
      final next = shiftDate(start, limit + 2);
      expect(plan(date: next, seen: seen), isEmpty);
      expect(plan(date: next, last: next, seen: seen), isEmpty);
      final second =
          plan(date: shiftDate(next, limit + 1), last: next, seen: seen).single;
      expect(second.key, next);
      expect(second.eventId, isNot(first.eventId));
      expect(second.shouldNotify, isTrue);
    },
  );
}
