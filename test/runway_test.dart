import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennywise/data/transaction_store.dart';
import 'package:pennywise/models/transaction_model.dart';
import 'package:pennywise/runway/runway_controller.dart';
import 'package:pennywise/runway/runway_plan.dart';
import 'package:pennywise/runway/runway_reminders.dart';
import 'package:pennywise/screens/runway_plan_screen.dart';
import 'package:pennywise/theme/app_theme.dart';
import 'package:pennywise/widgets/runway_card.dart';

import 'fake_runway.dart';
import 'fake_transaction_repository.dart';

// "Make it last": the picked incomes, the end day, the daily safe amount,
// the pace, and the reminders' words.

var _n = 0;
TransactionModel tx(
  TransactionType type,
  double amount,
  DateTime date, {
  String? id,
  String category = 'food',
  double? fee,
}) =>
    TransactionModel(
      id: id ?? 'r${_n++}',
      description: '${type.label} $amount',
      amount: amount,
      type: type,
      categoryId: category,
      date: date,
      fee: fee,
      account: Account.mpesa,
      toAccount: type == TransactionType.transfer ? Account.cash : null,
    );

DateTime d(int day, [int hour = 12]) => DateTime(2026, 12, day, hour);

void main() {
  final salary = tx(TransactionType.income, 31000, d(1, 9), id: 'salary',
      category: 'salary');
  final gift = tx(TransactionType.income, 500, d(2), id: 'gift',
      category: 'gift');
  final plan = RunwayPlan(incomeIds: ['salary'], endDay: d(31));

  group('RunwayStatus', () {
    test('only the picked income is the money', () {
      final s = RunwayStatus.of(plan, [salary, gift], d(1, 10));
      expect(s.pot, 31000);
      expect(s.start, DateTime(2026, 12, 1));
      expect(s.daysLeft, 31);
      expect(s.daily, 1000);
      expect(s.pace, RunwayPace.tooEarly);
    });

    test('today\'s amount stays the same all day as you spend', () {
      final lunch = tx(TransactionType.expense, 400, d(1, 13));
      final s = RunwayStatus.of(plan, [salary, lunch], d(1, 18));
      expect(s.daily, 1000); // worked out from this morning's money
      expect(s.leftToday, 600);
      expect(s.left, 30600);
    });

    test('spending on earlier days shares what is left over fewer days', () {
      final rent = tx(TransactionType.expense, 11000, d(1, 15));
      final s = RunwayStatus.of(plan, [salary, rent], d(11, 8));
      // 20,000 left on the morning of the 11th, 21 days to go.
      expect(s.daysLeft, 21);
      expect(s.dailyCents, 2000000 ~/ 21);
    });

    test('transfers and savings are not spending; fees are', () {
      final s = RunwayStatus.of(plan, [
        salary,
        tx(TransactionType.transfer, 5000, d(2), category: 'transfer', fee: 29),
        tx(TransactionType.savingsContribution, 3000, d(2), category: 'savings'),
      ], d(3));
      expect(s.spent, 29);
    });

    test('spending before the income or after the end day does not count',
        () {
      final s = RunwayStatus.of(plan, [
        salary,
        tx(TransactionType.expense, 900, DateTime(2026, 11, 30)),
        tx(TransactionType.expense, 900, DateTime(2027, 1, 1)),
      ], d(5));
      expect(s.spent, 0);
    });

    test('on track when the pace lasts to the end day', () {
      final s = RunwayStatus.of(plan, [
        salary,
        for (var day = 1; day <= 10; day++)
          tx(TransactionType.expense, 900, d(day)),
      ], d(10, 20));
      expect(s.pace, RunwayPace.onTrack);
      expect(s.runsOutOn, isNull);
    });

    test('behind when the pace runs out well before the end day', () {
      // 2,000 a day: 31,000 lasts 15.5 days, so to the 15th.
      final s = RunwayStatus.of(plan, [
        salary,
        for (var day = 1; day <= 10; day++)
          tx(TransactionType.expense, 2000, d(day)),
      ], d(10, 20));
      expect(s.pace, RunwayPace.behind);
      expect(s.runsOutOn, DateTime(2026, 12, 15));
      expect(s.daysShort, 16);
    });

    test('tight when it runs out 1 to 3 days early', () {
      // 1,100 a day for 10 days: 20,000 left lasts 18 more days, to the 28th.
      final s = RunwayStatus.of(plan, [
        salary,
        for (var day = 1; day <= 10; day++)
          tx(TransactionType.expense, 1100, d(day)),
      ], d(10, 20));
      expect(s.pace, RunwayPace.tight);
      expect(s.runsOutOn, DateTime(2026, 12, 28));
      expect(s.daysShort, 3);
    });

    test('after the end day: made it, or ran out so many days early', () {
      final made = RunwayStatus.of(plan, [
        salary,
        tx(TransactionType.expense, 30000, d(20)),
      ], DateTime(2027, 1, 1, 9));
      expect(made.ended, isTrue);
      expect(made.madeIt, isTrue);
      expect(made.left, 1000);

      final ran = RunwayStatus.of(plan, [
        salary,
        tx(TransactionType.expense, 20000, d(5)),
        tx(TransactionType.expense, 12000, d(26)),
      ], DateTime(2027, 1, 2));
      expect(ran.madeIt, isFalse);
      expect(ran.ranOutOn, DateTime(2026, 12, 26));
      expect(ran.daysEarly, 5);
    });

    test('a deleted income counts as nothing', () {
      final p = RunwayPlan(incomeIds: ['salary', 'gone'], endDay: d(31));
      final s = RunwayStatus.of(p, [salary], d(3));
      expect(s.missingIncomes, 1);
      expect(s.pot, 31000);
    });

    test('end day is stored as YYYY-MM-DD', () {
      expect(plan.endDayId, '2026-12-31');
      expect(RunwayPlan.parseDay('2026-12-31'), DateTime(2026, 12, 31));
      expect(RunwayPlan.parseDay('2026-02-30'), isNull);
      expect(RunwayPlan.parseDay(42), isNull);
    });
  });

  group('reminders', () {
    test('a morning each day from tomorrow, up to a week', () {
      final s = RunwayStatus.of(plan, [salary], d(1, 10));
      final list = runwaySchedule(s, d(1, 10));
      expect(list.length, 7);
      expect(list.first.$1, DateTime(2026, 12, 2, 8));
      expect(list.first.$2.title, 'Safe to spend today: KSh 1,033.33');
    });

    test('before 8 AM the first one is today', () {
      final s = RunwayStatus.of(plan, [salary], d(1, 6));
      expect(runwaySchedule(s, d(1, 6)).first.$1, DateTime(2026, 12, 1, 8));
    });

    test('the last days, the last day, and the morning after', () {
      final s = RunwayStatus.of(plan, [salary], d(28, 20));
      final list = runwaySchedule(s, d(28, 20));
      expect(list.map((e) => e.$2.title).toList(), [
        '3 days left: KSh 10,333.33 a day',
        '2 days left: KSh 15,500.00 a day',
        'Last day of your plan',
        RunwayMessages.ended.title,
      ]);
      expect(list.last.$1, DateTime(2027, 1, 1, 8));
    });

    test('pace warning names the day and the daily amount', () {
      final s = RunwayStatus.of(plan, [
        salary,
        for (var day = 1; day <= 10; day++)
          tx(TransactionType.expense, 2000, d(day)),
      ], d(10, 20));
      final m = RunwayMessages.paceWarning(s);
      expect(m.title, 'Slow down to make it last');
      expect(m.body, contains('15 Dec 2026, 16 days early'));
    });
  });

  group('screens', () {
    Future<(RunwayController, FakeRunwayRepository, FakeRunwayReminders,
        TransactionStore)> setUp(WidgetTester tester, {RunwayPlan? existing,
        List<TransactionModel>? txns}) async {
      final store = TransactionStore(FakeTransactionRepository(txns ?? [salary, gift]));
      final repo = FakeRunwayRepository(existing);
      final reminders = FakeRunwayReminders();
      final c = RunwayController(
        repository: repo,
        store: store,
        reminders: reminders,
        clock: () => d(1, 10),
      );
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: RunwayCard(
              controller: c,
              onOpenPlan: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => RunwayPlanScreen(controller: c, store: store),
              )),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return (c, repo, reminders, store);
    }

    testWidgets('no plan: invites; ticking an income and saving starts one',
        (tester) async {
      final (_, repo, reminders, _) = await setUp(tester);
      expect(find.byKey(const Key('runway-invite')), findsOneWidget);

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.text('New plan'), findsOneWidget);
      await tester.tap(find.byKey(const Key('runway-income-salary')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('runway-preview')), findsOneWidget);
      await tester.tap(find.byKey(const Key('runway-save')));
      await tester.pumpAndSettle();

      expect(repo.plan?.incomeIds, ['salary']);
      expect(repo.plan?.endDay, DateTime(2026, 12, 31));
      expect(reminders.permissionRequests, 1);
      expect(find.byKey(const Key('runway-daily')), findsOneWidget);
      expect(find.text('KSh 1,000.00'), findsOneWidget);
    });

    testWidgets('a running plan shows the daily amount and stops on request',
        (tester) async {
      final (_, repo, reminders, _) = await setUp(tester, existing: plan);
      expect(find.text('KSh 1,000.00'), findsOneWidget);
      expect(find.text('Too early to tell your pace'), findsOneWidget);
      expect(reminders.synced.last?.dailyCents, 100000);

      await tester.tap(find.byKey(const Key('runway-card')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('runway-stop')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop plan').last);
      await tester.pumpAndSettle();
      expect(repo.plan, isNull);
      expect(reminders.cancels, greaterThan(0));
      expect(find.byKey(const Key('runway-invite')), findsOneWidget);
    });
  });

  test('reminder settings default to both on', () {
    const s = RunwayReminderSettings();
    expect(s.morning && s.pace, isTrue);
  });
}
