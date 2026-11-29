import '../models/ledger.dart';
import '../models/transaction_model.dart';

/// "Make it last": the incomes the user picked and the last day that money
/// has to last until.
///
/// Stored at `users/{uid}/plans/current`. Only one plan runs at a time.
/// Unlike a budget (a limit for a calendar month), a plan starts on the day
/// of its earliest picked income and ends on any day the user chooses.
class RunwayPlan {
  RunwayPlan({required List<String> incomeIds, required DateTime endDay})
      : incomeIds = List.unmodifiable(incomeIds),
        endDay = DateTime(endDay.year, endDay.month, endDay.day);

  /// Ids of the income transactions the money comes from.
  final List<String> incomeIds;

  /// The last day the money has to cover (local midnight).
  final DateTime endDay;

  /// Most incomes one plan can hold (the rules allow the same).
  static const maxIncomes = 30;

  /// The stored form of [endDay], e.g. "2026-12-31".
  String get endDayId => dayId(endDay);

  /// e.g. 31 December 2026 -> "2026-12-31"
  static String dayId(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// The day "2026-12-31" names, or null if it isn't one.
  static DateTime? parseDay(Object? value) {
    if (value is! String) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (m == null) return null;
    final d = DateTime(
        int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    return dayId(d) == value ? d : null;
  }
}

/// How the plan is going.
enum RunwayPace {
  /// Fewer than three days in: too early to judge the pace.
  tooEarly,

  /// At this pace the money lasts to the end.
  onTrack,

  /// At this pace it runs out 1 to 3 days early.
  tight,

  /// It runs out more than 3 days early, or has already run out.
  behind,
}

/// The plan's numbers on one day, worked out from the transactions.
///
/// Spending is counted exactly as everywhere else in the app (see
/// [Ledger.spendingCents]): expenses, fees and loan interest, minus refunds.
/// Transfers, savings and loan principal don't count. All spending from the
/// first picked income's day to the end day counts, whichever account it
/// came from, because money is money.
class RunwayStatus {
  RunwayStatus._({
    required this.plan,
    required this.start,
    required this.today,
    required this.potCents,
    required this.spentCents,
    required this.spentTodayCents,
    required this.daysLeft,
    required this.dailyCents,
    required this.pace,
    required this.runsOutOn,
    required this.daysShort,
    required this.ranOutOn,
    required this.missingIncomes,
  });

  factory RunwayStatus.of(
    RunwayPlan plan,
    Iterable<TransactionModel> transactions,
    DateTime now,
  ) {
    final today = _day(now);
    final ids = plan.incomeIds.toSet();
    final incomes = [
      for (final t in transactions)
        if (ids.contains(t.id) && t.type == TransactionType.income) t,
    ];
    final pot = incomes.fold<int>(0, (s, t) => s + Ledger.toCents(t.amount));
    final start = incomes.isEmpty
        ? today
        : _day(incomes
            .map((t) => t.date)
            .reduce((a, b) => a.isBefore(b) ? a : b));
    final endEx = _addDays(plan.endDay, 1);

    // Spending per day over the plan.
    final byDay = <DateTime, List<TransactionModel>>{};
    for (final t in transactions) {
      if (t.date.isBefore(start) || !t.date.isBefore(endEx)) continue;
      byDay.putIfAbsent(_day(t.date), () => []).add(t);
    }
    final daily = {
      for (final e in byDay.entries) e.key: Ledger.of(e.value).spendingCents,
    };
    final spent = daily.values.fold<int>(0, (s, c) => s + c);
    final spentToday = daily[today] ?? 0;

    // The first day the spending so far passed the money.
    DateTime? ranOutOn;
    var running = 0;
    for (final day in daily.keys.toList()..sort()) {
      running += daily[day]!;
      if (running > pot) {
        ranOutOn = day;
        break;
      }
    }

    final daysLeft = _daysBetween(today, endEx).clamp(0, 100000);
    final left = pot - spent;

    // Today's amount: what was left this morning, shared over the days left
    // (today included). It stays the same all day as you spend.
    final leftThisMorning = pot - (spent - spentToday);
    final perDay = daysLeft == 0 || leftThisMorning <= 0
        ? 0
        : leftThisMorning ~/ daysLeft;

    // Pace: the average a day so far (today included) carried forward.
    final daysSoFar = _daysBetween(start, today) + 1;
    DateTime? runsOutOn;
    var daysShort = 0;
    RunwayPace pace;
    if (left <= 0 && spent > 0) {
      runsOutOn = ranOutOn ?? today;
      daysShort = _daysBetween(runsOutOn, plan.endDay).clamp(0, 100000);
      pace = RunwayPace.behind;
    } else {
      final average = spent / daysSoFar;
      if (average > 0) {
        // The last day the money still covers at this pace.
        final lasting = _addDays(today, (left / average).floor());
        if (lasting.isBefore(plan.endDay)) {
          runsOutOn = lasting;
          daysShort = _daysBetween(lasting, plan.endDay);
        }
      }
      pace = daysSoFar < 3
          ? RunwayPace.tooEarly
          : daysShort == 0
              ? RunwayPace.onTrack
              : daysShort <= 3
                  ? RunwayPace.tight
                  : RunwayPace.behind;
    }

    return RunwayStatus._(
      plan: plan,
      start: start,
      today: today,
      potCents: pot,
      spentCents: spent,
      spentTodayCents: spentToday,
      daysLeft: daysLeft,
      dailyCents: perDay,
      pace: pace,
      runsOutOn: runsOutOn,
      daysShort: daysShort,
      ranOutOn: ranOutOn,
      missingIncomes: ids.length - incomes.length,
    );
  }

  final RunwayPlan plan;

  /// The first day counted: the day of the earliest picked income.
  final DateTime start;
  final DateTime today;

  /// The picked incomes, added up.
  final int potCents;

  /// Spending from [start] to the end day.
  final int spentCents;
  final int spentTodayCents;

  /// Days still to cover, today included. 0 once the plan has ended.
  final int daysLeft;

  /// How much can be spent each day, today included, for the money to last.
  final int dailyCents;

  final RunwayPace pace;

  /// At the current pace, the last day the money covers; null when it
  /// lasts to the end.
  final DateTime? runsOutOn;

  /// How many days before the end day the money runs out at this pace.
  final int daysShort;

  /// The day spending first went over the money, if it has.
  final DateTime? ranOutOn;

  /// Picked incomes that no longer exist (deleted, or changed to another
  /// type). They count as nothing.
  final int missingIncomes;

  int get leftCents => potCents - spentCents;

  /// What is left of today's amount; negative when today went over it.
  int get leftTodayCents => dailyCents - spentTodayCents;

  /// The end day has passed.
  bool get ended => daysLeft == 0;

  /// Ended with money still there (or exactly none).
  bool get madeIt => ranOutOn == null;

  /// How many days early the money ran out (0 if it didn't).
  int get daysEarly =>
      ranOutOn == null ? 0 : _daysBetween(ranOutOn!, plan.endDay);

  double get pot => Ledger.fromCents(potCents);
  double get spent => Ledger.fromCents(spentCents);
  double get left => Ledger.fromCents(leftCents);
  double get daily => Ledger.fromCents(dailyCents);
  double get leftToday => Ledger.fromCents(leftTodayCents);
  double get spentToday => Ledger.fromCents(spentTodayCents);

  /// What a day's amount would be on [day] if nothing more were spent
  /// before then (for reminders scheduled ahead).
  int dailyCentsOn(DateTime day) {
    final days = _daysBetween(_day(day), _addDays(plan.endDay, 1));
    if (days <= 0 || leftCents <= 0) return 0;
    return leftCents ~/ days;
  }

  /// Days from [day] to the end day, [day] included.
  int daysLeftOn(DateTime day) =>
      _daysBetween(_day(day), _addDays(plan.endDay, 1)).clamp(0, 100000);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

/// Whole days from [a] to [b] (both midnights), safe across clock changes.
int _daysBetween(DateTime a, DateTime b) =>
    (b.difference(a).inHours / 24).round();
