import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'assessment_models.dart';
import 'evidence.dart';
import 'kb_models.dart';

enum SkillMilestoneKind {
  firstAchievement('first_achievement'),
  stageReached('stage_reached'),
  proficiency('proficiency'),
  mastery('mastery'),
  maintenanceLapse('maintenance_lapse');

  const SkillMilestoneKind(this.wireName);
  final String wireName;
}

String milestoneEventId({
  required String activationId,
  required String kind,
  required String key,
}) {
  final bytes =
      sha256.convert(utf8.encode('$activationId|$kind|$key')).bytes.toList();
  bytes[6] = (bytes[6] & 15) | 0x50;
  bytes[8] = (bytes[8] & 63) | 0x80;
  final hex =
      bytes.take(16).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

int milestoneNotificationId(String eventId) =>
    8000 +
    int.parse(
          sha256.convert(utf8.encode(eventId)).toString().substring(0, 8),
          radix: 16,
        ) %
        1000;

class PlannedSkillMilestoneEvent {
  const PlannedSkillMilestoneEvent({
    required this.eventId,
    required this.activationId,
    required this.skillKey,
    required this.kind,
    this.stageKey,
    required this.key,
    required this.silent,
    required this.title,
    required this.body,
  });
  final String eventId, activationId, skillKey, key, title, body;
  final SkillMilestoneKind kind;
  final String? stageKey;
  final bool silent;
  bool get shouldNotify => !silent;
  int get notificationId => milestoneNotificationId(eventId);
  Map<String, dynamic> get payload => {
    'silent': silent,
    'milestone_key': key,
    'skill_key': skillKey,
    'route': 'skills',
  };
}

List<PlannedSkillMilestoneEvent> planMilestoneEvents({
  required String activationId,
  required SkillDef skill,
  required Assessment current,
  required Assessment? baseline,
  required Set<String> existingEventIds,
  required String asOf,
  required String activationStartedOn,
  String? lastMaintenanceLogDate,
  bool isResume = false,
}) {
  final events = <PlannedSkillMilestoneEvent>[];
  final seen = {...existingEventIds};
  bool previous(String key) => const {
    'current',
    'historical_only',
  }.contains(baseline?.milestones[key]?.state);
  void emit(
    SkillMilestoneKind kind,
    String key,
    String body,
    bool previouslySatisfied, {
    String? stageKey,
  }) {
    final id = milestoneEventId(
      activationId: activationId,
      kind: kind.wireName,
      key: key,
    );
    if (seen.add(id)) {
      events.add(
        PlannedSkillMilestoneEvent(
          eventId: id,
          activationId: activationId,
          skillKey: skill.key,
          kind: kind,
          stageKey: stageKey,
          key: key,
          silent: isResume || previouslySatisfied,
          title: skill.name,
          body: body,
        ),
      );
    }
  }

  if (current.milestones['first_achievement']?.state == 'current') {
    emit(
      SkillMilestoneKind.firstAchievement,
      'first_achievement',
      'Your first achievement is recorded.',
      previous('first_achievement'),
    );
  }
  const complete = {'verified', 'attested'};
  for (final stage in current.stages.where(
    (s) => complete.contains(s.status),
  )) {
    final label = skill.stage(stage.key)?.name ?? stage.key;
    emit(
      SkillMilestoneKind.stageReached,
      stage.key,
      stage.status == 'verified'
          ? '$label verified by workout logs.'
          : '$label self-confirmed.',
      complete.contains(baseline?.stage(stage.key)?.status),
      stageKey: stage.key,
    );
  }
  final proficient = current.milestones['proficiency']?.state == 'current';
  if (proficient) {
    emit(
      SkillMilestoneKind.proficiency,
      'proficiency',
      'You reached proficiency.',
      previous('proficiency'),
    );
  }
  if (current.mastered) {
    emit(
      SkillMilestoneKind.mastery,
      'mastery',
      'You reached mastery.',
      baseline?.mastered == true || previous('mastery'),
    );
  }
  final date = lastMaintenanceLogDate ?? activationStartedOn;
  if (proficient &&
      skill.maintenance != null &&
      daysBetween(asOf, date) > skill.policy.maintenanceStaleDays) {
    emit(
      SkillMilestoneKind.maintenanceLapse,
      date,
      'Your maintenance practice is due.',
      baseline?.milestones['proficiency']?.state == 'current' &&
          daysBetween(activationStartedOn, date) >
              skill.policy.maintenanceStaleDays,
    );
  }
  return events;
}
