import 'local_date.dart';

/// The explicit "as of" point of a computation. The engine never reads a clock: the caller supplies both the
/// instant (UTC) and the local calendar date that instant falls on in the person's zone.
class AsOf {
  AsOf({required DateTime instantUtc, required this.localDate}) : instantUtc = instantUtc.toUtc();

  final DateTime instantUtc;
  final LocalDate localDate;
}

/// When something was observed. [occurredAtUtc] is null for day-resolution records (for example every historical
/// check-in); such records carry only [localDate]. A time is never invented for them, and `created_at`
/// (first-sync time) is never an observation time.
class ObservationStamp {
  const ObservationStamp({required this.localDate, this.occurredAtUtc}) : _historicalCheckin = false;

  const ObservationStamp.historicalCheckin(this.localDate)
      : occurredAtUtc = null,
        _historicalCheckin = true;

  final bool _historicalCheckin;

  final LocalDate localDate;
  final DateTime? occurredAtUtc;
}

/// Implemented by normalized inputs that have an observation time.
abstract interface class Observed {
  ObservationStamp get observation;
}

/// Controls local-date eligibility for observations other than historical check-ins.
abstract interface class DayResolutionPolicy {
  bool includes(LocalDate observationDate, AsOf asOf);
}

/// Only days strictly before the as-of local date.
class PriorDaysOnlyPolicy implements DayResolutionPolicy {
  const PriorDaysOnlyPolicy();

  @override
  bool includes(LocalDate observationDate, AsOf asOf) => observationDate.isBefore(asOf.localDate);
}

/// Days up to and including the as-of local date.
class ThroughAsOfDatePolicy implements DayResolutionPolicy {
  const ThroughAsOfDatePolicy();

  @override
  bool includes(LocalDate observationDate, AsOf asOf) => !observationDate.isAfter(asOf.localDate);
}

/// An inclusive range of local dates, measured in each record's own stored `local_date`.
class HistoryWindow {
  HistoryWindow({required this.start, required this.end}) {
    if (start.isAfter(end)) throw ArgumentError('Window start $start is after end $end');
  }

  /// A window of exactly [inclusiveDays] calendar days that includes [end] (so `end - (inclusiveDays - 1)` .. `end`).
  /// Whether a model's "N days" means this or something else is the model's decision; this name is explicit on purpose.
  factory HistoryWindow.endingAt(LocalDate end, {required int inclusiveDays}) {
    if (inclusiveDays < 1) throw ArgumentError.value(inclusiveDays, 'inclusiveDays', 'must be at least 1');
    return HistoryWindow(start: end.addDays(-(inclusiveDays - 1)), end: end);
  }

  final LocalDate start;
  final LocalDate end;

  bool contains(LocalDate date) => !date.isBefore(start) && !date.isAfter(end);

  int get lengthDays => start.daysUntil(end) + 1;
}

/// True when the observation may be used as of [asOf].
/// * With an instant: it must not be after [AsOf.instantUtc].
/// * Historical check-ins require a strictly prior local day regardless of [policy].
/// * Other day-resolution inputs default to [PriorDaysOnlyPolicy] when [policy] is omitted.
/// `created_at` is never an observation time and no timestamp is ever synthesized for a day-resolution record.
bool isObservedBy(
  ObservationStamp stamp,
  AsOf asOf, [
  DayResolutionPolicy policy = const PriorDaysOnlyPolicy(),
]) {
  final at = stamp.occurredAtUtc;
  if (at != null) return !at.toUtc().isAfter(asOf.instantUtc);
  if (stamp._historicalCheckin) return const PriorDaysOnlyPolicy().includes(stamp.localDate, asOf);
  return policy.includes(stamp.localDate, asOf);
}

/// Keeps the items observed by [asOf] (and inside [window], when given). Input order is preserved; sort first.
/// Defaults [dayResolutionPolicy] to [PriorDaysOnlyPolicy] while preserving explicit caller overrides for
/// non-check-in day-resolution records (existing M1/M3/M4 callers remain compatible).
List<T> causalFilter<T extends Observed>(
  Iterable<T> items, {
  required AsOf asOf,
  DayResolutionPolicy dayResolutionPolicy = const PriorDaysOnlyPolicy(),
  HistoryWindow? window,
}) {
  final out = <T>[];
  for (final item in items) {
    final stamp = item.observation;
    if (!isObservedBy(stamp, asOf, dayResolutionPolicy)) continue;
    if (window != null && !window.contains(stamp.localDate)) continue;
    out.add(item);
  }
  return out;
}
