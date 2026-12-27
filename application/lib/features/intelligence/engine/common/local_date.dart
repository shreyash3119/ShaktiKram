/// A calendar date without time or zone ("2026-12-23"), as stored in `local_date` columns.
///
/// Pure Dart (no clock, no zone). Arithmetic goes through UTC midnight, so daylight-saving changes never matter.
class LocalDate implements Comparable<LocalDate> {
  const LocalDate._(this.year, this.month, this.day);

  /// Throws [ArgumentError] when the date does not exist (for example 2026-02-30).
  factory LocalDate(int year, int month, int day) {
    final check = DateTime.utc(year, month, day);
    if (check.year != year || check.month != month || check.day != day) {
      throw ArgumentError('Invalid calendar date $year-$month-$day');
    }
    return LocalDate._(year, month, day);
  }

  /// Strict `yyyy-mm-dd`. Throws [FormatException] otherwise.
  factory LocalDate.parse(String text) {
    final parsed = tryParse(text);
    if (parsed == null) throw FormatException('Not a yyyy-mm-dd date', text);
    return parsed;
  }

  static final RegExp _pattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Strict `yyyy-mm-dd`, or null when the text is not a real calendar date.
  static LocalDate? tryParse(String? text) {
    if (text == null) return null;
    final m = _pattern.firstMatch(text);
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    final check = DateTime.utc(y, mo, d);
    if (check.year != y || check.month != mo || check.day != d) return null;
    return LocalDate._(y, mo, d);
  }

  final int year;
  final int month;
  final int day;

  DateTime get _utcMidnight => DateTime.utc(year, month, day);

  /// Whole days from this date to [other] (positive when [other] is later).
  int daysUntil(LocalDate other) => other._utcMidnight.difference(_utcMidnight).inDays;

  LocalDate addDays(int days) {
    final moved = _utcMidnight.add(Duration(days: days));
    return LocalDate._(moved.year, moved.month, moved.day);
  }

  bool isBefore(LocalDate other) => compareTo(other) < 0;
  bool isAfter(LocalDate other) => compareTo(other) > 0;

  @override
  int compareTo(LocalDate other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  @override
  bool operator ==(Object other) =>
      other is LocalDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  String toJson() => toString();
}

/// Completed years between [dateOfBirth] and [on]. Negative when [on] is before the birth date.
/// A 29 February birthday counts from 1 March in non-leap years.
int ageInYears(LocalDate dateOfBirth, LocalDate on) {
  var years = on.year - dateOfBirth.year;
  final beforeBirthday =
      on.month < dateOfBirth.month || (on.month == dateOfBirth.month && on.day < dateOfBirth.day);
  if (beforeBirthday) years -= 1;
  return years;
}
