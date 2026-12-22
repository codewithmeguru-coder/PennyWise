import 'monthly_summary.dart';
import 'transaction_model.dart';

/// Average spending per day, week and month over a stretch of days.
///
/// Pure calculation over transactions already loaded. "Spending" is the
/// ledger's (through [MonthlySummary.between]), so the total matches Home and
/// the reports: expenses + fees + interest − refunds; never transfers,
/// savings or loan principal.
///
/// Only days that can have data are counted: not days still to come, and not
/// days before the user's first transaction. Within that, every day counts,
/// days with no spending and today included.
class SpendingAverage {
  const SpendingAverage._({
    required this.firstDay,
    required this.lastDay,
    required this.total,
    required this.days,
    required this.spendingDays,
    required this.months,
    required this.startsLate,
  });

  /// The averages from [from] to [to], both days included (local time), or
  /// null when none of those days can be counted.
  static SpendingAverage? between({
    required List<TransactionModel> transactions,
    required DateTime from,
    required DateTime to,
    required DateTime now,
  }) {
    if (transactions.isEmpty) return null;
    final firstRecorded = _day(
      transactions
          .map((t) => t.date)
          .reduce((a, b) => a.isBefore(b) ? a : b),
    );
    var first = _day(from);
    final startsLate = first.isBefore(firstRecorded);
    if (startsLate) first = firstRecorded;
    var last = _day(to);
    if (last.isAfter(_day(now))) last = _day(now);
    if (last.isBefore(first)) return null;

    final end = DateTime(last.year, last.month, last.day + 1);
    final byDay = <DateTime, List<TransactionModel>>{};
    for (final t in transactions) {
      if (t.date.isBefore(first) || !t.date.isBefore(end)) continue;
      byDay.putIfAbsent(_day(t.date), () => []).add(t);
    }
    double spent(List<TransactionModel> list) => MonthlySummary.between(
      transactions: list,
      start: first,
      end: end,
    ).expenses;

    return SpendingAverage._(
      firstDay: first,
      lastDay: last,
      total: spent([for (final list in byDay.values) ...list]),
      days: _daysBetween(first, end),
      spendingDays: byDay.values.where((list) => spent(list) > 0).length,
      months: _monthsIn(first, end),
      startsLate: startsLate,
    );
  }

  /// First and last day counted.
  final DateTime firstDay;
  final DateTime lastDay;

  /// Everything spent on those days.
  final double total;

  /// Days counted, days with no spending included.
  final int days;

  /// Days on which something was spent.
  final int spendingDays;

  /// Calendar months counted; part of a month counts as the fraction of its
  /// days. So 1 – 30 November is exactly 1, and 1 – 15 November is 0.5.
  final double months;

  /// The period asked for began before the first transaction, so counting
  /// starts at that transaction instead.
  final bool startsLate;

  double get perDay => total / days;
  double get perWeek => total / days * 7;
  double get perMonth => total / months;

  /// Less than a full week (month) was counted, so [perWeek] ([perMonth]) is
  /// what one would cost at this pace.
  bool get weekIsEstimate => days < 7;
  bool get monthIsEstimate => months < 1 - 1e-9;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Counted in UTC, so a daylight-saving change can't lose a day.
  static int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  static double _monthsIn(DateTime first, DateTime end) {
    var months = 0.0;
    var from = first;
    while (from.isBefore(end)) {
      final monthStart = DateTime(from.year, from.month);
      final nextMonth = DateTime(from.year, from.month + 1);
      final to = nextMonth.isBefore(end) ? nextMonth : end;
      months += _daysBetween(from, to) / _daysBetween(monthStart, nextMonth);
      from = to;
    }
    return months;
  }
}
