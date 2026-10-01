const String dailyPeriod = 'daily';
const String weeklyPeriod = 'weekly';
const String monthlyPeriod = 'monthly';
const String yearlyPeriod = 'yearly';

String deriveSnapshotPeriodType(String from, String to) {
  final start = DateTime.parse(from);
  final end = DateTime.parse(to);
  final days = _inclusiveDayCount(start, end);

  if (days == 1) return dailyPeriod;
  if (days == 7) return weeklyPeriod;
  if (start.day == 1 && start.year == end.year && start.month == end.month) {
    return monthlyPeriod;
  }
  if (start.year == end.year &&
      start.month == DateTime.january &&
      start.day == 1 &&
      end.month == DateTime.december &&
      end.day == 31) {
    return yearlyPeriod;
  }
  return monthlyPeriod;
}

class ComparisonRange {
  final String from;
  final String to;

  const ComparisonRange({required this.from, required this.to});
}

ComparisonRange resolveComparisonRange(
  String comparisonType,
  String fromDate,
  String toDate, {
  String? comparisonFromDate,
  String? comparisonToDate,
}) {
  final from = DateTime.parse(fromDate);
  final to = DateTime.parse(toDate);

  switch (comparisonType) {
    case 'custom':
      return ComparisonRange(
        from: _startOfDay(DateTime.parse(comparisonFromDate ?? fromDate)),
        to: _endOfDay(DateTime.parse(comparisonToDate ?? toDate)),
      );
    case 'same_period_last_year':
      return ComparisonRange(
        from: _startOfDay(_addYears(from, -1)),
        to: _endOfDay(_addYears(to, -1)),
      );
    case 'year_to_date':
      return ComparisonRange(
        from: _startOfDay(DateTime(to.year)),
        to: _endOfDay(to),
      );
    case 'rolling_average':
    case 'previous_period':
    default:
      return buildPreviousPeriodRange(fromDate, toDate);
  }
}

ComparisonRange buildPreviousPeriodRange(String fromDate, String toDate) {
  final from = DateTime.parse(fromDate);
  final to = DateTime.parse(toDate);
  final days = _inclusiveDayCount(from, to);
  return ComparisonRange(
    from: _startOfDay(from.subtract(Duration(days: days))),
    to: _endOfDay(from.subtract(const Duration(days: 1))),
  );
}

int _inclusiveDayCount(DateTime from, DateTime to) {
  final start = DateTime(from.year, from.month, from.day);
  final end = DateTime(to.year, to.month, to.day);
  return end.difference(start).inDays + 1;
}

DateTime _addYears(DateTime date, int years) {
  final targetYear = date.year + years;
  final lastDay = DateTime(targetYear, date.month + 1, 0).day;
  final targetDay = date.day > lastDay ? lastDay : date.day;
  return DateTime(targetYear, date.month, targetDay);
}

String _startOfDay(DateTime date) => '${_dateOnly(date)}T00:00:00';

String _endOfDay(DateTime date) => '${_dateOnly(date)}T23:59:59';

String _dateOnly(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
