import 'package:flutter_test/flutter_test.dart';
import 'package:shaktikram/features/training/data/missed_shift.dart';
import 'package:shaktikram/features/training/data/training_management_service.dart';
import 'package:shaktikram/features/training/data/training_models.dart';

ScheduleEntry e(String id, String date, {String status = 'planned', bool rest = false}) =>
    ScheduleEntry(id: id, localDate: date, status: status, isRestDay: rest);

Map<String, ScheduleEntry> by(List<ScheduleEntry> l) => {for (final x in l) x.localDate: x};

void main() {
  group('planShift', () {
    // 2026-11-09 is a Monday.
    test('lands on an empty day', () {
      final m = e('m', '2026-11-09');
      final plan = planShift(missed: m, from: '2026-11-11', byDate: by([m]));
      expect(plan!.moves.map((x) => '${x.entry.id}>${x.to}'), ['m>2026-11-11']);
      expect(plan.absorbed, isNull);
    });

    test('pushes planned workouts along until an open day absorbs the last one', () {
      final m = e('m', '2026-11-09');
      final a = e('a', '2026-11-11');
      final b = e('b', '2026-11-12');
      final rest = e('r', '2026-11-13', rest: true);
      final plan = planShift(missed: m, from: '2026-11-11', byDate: by([m, a, b, rest]));
      expect(plan!.moves.map((x) => '${x.entry.id}>${x.to}'), ['m>2026-11-11', 'a>2026-11-12', 'b>2026-11-13']);
      expect(plan.absorbed!.id, 'r');
    });

    test('steps over finished days', () {
      final m = e('m', '2026-11-09');
      final done = e('d', '2026-11-11', status: 'completed');
      final plan = planShift(missed: m, from: '2026-11-11', byDate: by([m, done]));
      expect(plan!.moves.single.to, '2026-11-12');
    });

    test('never lands on a locked Sunday', () {
      final m = e('m', '2026-11-09');
      // Fri 13th planned, Sat 14th planned, Sun 15th locked, Mon 16th empty (next week).
      final plan = planShift(
        missed: m,
        from: '2026-11-13',
        byDate: by([m, e('f', '2026-11-13'), e('s', '2026-11-14')]),
        alwaysOffSunday: true,
        stopAtWeekEnd: false,
      );
      expect(plan!.moves.map((x) => x.to), ['2026-11-13', '2026-11-14', '2026-11-16']);
    });

    test('stops at the end of the week and moves nothing', () {
      final m = e('m', '2026-11-09');
      final plan = planShift(
        missed: m,
        from: '2026-11-14',
        byDate: by([m, e('s', '2026-11-14'), e('u', '2026-11-15')]),
      );
      expect(plan, isNull);
    });

    test('without pushing, planned days are stepped over', () {
      final m = e('m', '2026-11-09');
      final plan = planShift(
        missed: m,
        from: '2026-11-11',
        byDate: by([m, e('a', '2026-11-11'), e('b', '2026-11-12')]),
        pushPlanned: false,
      );
      expect(plan!.moves.map((x) => '${x.entry.id}>${x.to}'), ['m>2026-11-13']);
    });
  });

  group('Sunday lock in planDays', () {
    ActiveSplit split(String pattern, int n, {bool off = true}) => ActiveSplit(
      splitId: 's',
      versionId: 'v',
      name: 'S',
      pattern: pattern,
      alwaysOffSunday: off,
      days: [
        for (var i = 0; i < n; i++)
          SplitDay(id: 'd$i', position: i + 1, label: 'Day ${i + 1}'),
      ],
    );

    test('a rolling split rests on Sunday without using up a day', () {
      final plan = planDays(split('rolling', 3), '2026-11-14', 4); // Sat, Sun, Mon, Tue
      expect(plan.map((p) => p.day.label), ['Day 1', 'Sunday off', 'Day 2', 'Day 3']);
      expect(plan[1].sundayOff, isTrue);
    });

    test('a weekly split keeps its Sunday as a rest day', () {
      final plan = planDays(split('fixed_weekly', 7), '2026-11-15', 1);
      expect(plan.single.sundayOff, isTrue);
    });

    test('off by default', () {
      final plan = planDays(split('rolling', 3, off: false), '2026-11-14', 3);
      expect(plan.any((p) => p.sundayOff), isFalse);
    });
  });
}
