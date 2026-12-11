import 'training_models.dart';

/// One workout moving to a new date.
class ShiftMove {
  const ShiftMove(this.entry, this.to);
  final ScheduleEntry entry;
  final String to;
}

/// What moving a missed workout forward would do: [moves] in order (the missed workout first, then each workout it
/// pushed along), and [absorbed], the rest or skipped day entry that the last move took the place of (null when it
/// landed on a day with no entry).
class ShiftPlan {
  const ShiftPlan(this.moves, this.absorbed);
  final List<ShiftMove> moves;
  final ScheduleEntry? absorbed;
}

String _plus(String date, int days) {
  final d = DateTime.parse(date);
  final n = DateTime.utc(d.year, d.month, d.day + days);
  return '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

int _weekday(String date) => DateTime.parse(date).weekday;

/// The workout [missed] goes onto [from] (a later date). A workout already planned there is pushed to the next day, and
/// so on until a day with no workout takes the last one: a day with no entry, a rest day or a skipped day (an open day).
/// Finished workouts are never moved: a finished day is stepped over.
///
/// With [pushPlanned] false nothing is displaced: planned days are stepped over and the workout takes the first open
/// day.
///
/// [alwaysOffSunday] steps over Sundays (nothing lands on them). [stopAtWeekEnd] ends the search at the end of
/// [from]'s Monday-to-Sunday week; when no open day is found by then nothing moves and null is returned, so a shift
/// never spills into the next week.
ShiftPlan? planShift({
  required ScheduleEntry missed,
  required String from,
  required Map<String, ScheduleEntry> byDate,
  bool alwaysOffSunday = false,
  bool stopAtWeekEnd = true,
  bool pushPlanned = true,
}) {
  final weekEnd = _plus(from, 7 - _weekday(from)); // that week's Sunday
  final moves = <ShiftMove>[];
  var carry = missed;
  var date = from;
  for (var guard = 0; guard < 90; guard++) {
    if (stopAtWeekEnd && date.compareTo(weekEnd) > 0) return null;
    if (alwaysOffSunday && _weekday(date) == 7) {
      date = _plus(date, 1);
      continue;
    }
    final here = byDate[date];
    final open0 =
        here == null ||
        here.isRestDay ||
        here.status == 'skipped' ||
        here.status == 'rescheduled' ||
        here.status == 'replaced';
    if (here != null &&
        (here.status == 'completed' || (!pushPlanned && !open0))) {
      date = _plus(date, 1);
      continue;
    }
    final open =
        here == null ||
        here.isRestDay ||
        here.status == 'skipped' ||
        here.status == 'rescheduled' ||
        here.status == 'replaced';
    moves.add(ShiftMove(carry, date));
    if (open) return ShiftPlan(moves, here);
    carry = here;
    date = _plus(date, 1);
  }
  return null;
}
