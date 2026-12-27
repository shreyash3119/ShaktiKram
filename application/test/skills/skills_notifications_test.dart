import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/core/notifications/notification_gateway.dart';
import 'package:shaktikram/core/notifications/reminder_planner.dart';
import 'package:shaktikram/core/notifications/reminder_settings.dart';

class _RecordingGateway extends NoNotificationGateway {
  final List<({String title, String body, int? id, String? payload, ReminderChannel? channel})> shown = [];

  @override
  Future<void> showNow(
    String title,
    String body, {
    int? id,
    String? payload,
    ReminderChannel? channel,
  }) async {
    shown.add((title: title, body: body, id: id, payload: payload, channel: channel));
  }
}

void main() {
  test('skills practice reminders are off by default', () {
    const settings = ReminderSettings();
    expect(settings.skills, isFalse);
    final planned = planReminders(settings: settings, now: DateTime(2026, 12, 24, 9));
    expect(planned.where((r) => r.channel == ReminderChannel.skills), isEmpty);
    expect(planned.where((r) => r.id >= 7000 && r.id < 8000), isEmpty);
  });

  test('skills practice reminders use reserved ids 7000-7999 on chosen days', () {
    const settings = ReminderSettings(
      workout: false,
      leaveForGym: false,
      supplements: false,
      water: false,
      reassessment: false,
      syncReminder: false,
      skills: true,
      skillsDays: (1 << 0) | (1 << 2) | (1 << 4), // Mon, Wed, Fri
      skillsMinutes: 17 * 60 + 30,
    );
    final planned = planReminders(settings: settings, now: DateTime(2026, 12, 24, 9));
    expect(planned, hasLength(3));
    for (final r in planned) {
      expect(r.channel, ReminderChannel.skills);
      expect(r.id, inInclusiveRange(7000, 7999));
      expect(r.repeat, ReminderRepeat.weekly);
    }
    expect(planned.map((r) => r.id).toList(), [7001, 7003, 7005]);
  });

  test('NotificationGateway.showNow keeps defaults and passes skill id/channel/payload', () async {
    final gw = _RecordingGateway();
    await gw.showNow('Test', 'Body');
    await gw.showNow('Skill', 'Milestone', id: 8123, payload: 'skills:l_sit', channel: ReminderChannel.skills);
    expect(gw.shown[0].id, isNull);
    expect(gw.shown[1].id, 8123);
    expect(gw.shown[1].payload, 'skills:l_sit');
    expect(gw.shown[1].channel, ReminderChannel.skills);
  });

  test('isSkillsNotificationPayload matches milestones and scheduled practice nudges only', () {
    expect(isSkillsNotificationPayload('skills:l_sit'), isTrue);
    expect(isSkillsNotificationPayload('skills:'), isTrue);
    expect(isSkillsNotificationPayload('v1|skills_reminders|weekly|18:0|1|x|UTC|Skill practice|Body'), isTrue);
    expect(isSkillsNotificationPayload('v1|workout_reminders|weekly|18:0|1|x|UTC|Time to train|Body'), isFalse);
  });
}
