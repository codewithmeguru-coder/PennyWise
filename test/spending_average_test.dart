import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennywise/data/transaction_store.dart';
import 'package:pennywise/models/spending_average.dart';
import 'package:pennywise/models/transaction_model.dart';
import 'package:pennywise/privacy/savings_privacy.dart';
import 'package:pennywise/screens/average_spending_screen.dart';
import 'package:pennywise/theme/app_theme.dart';

import 'app_drawer_test.dart' show openMenu, tapInDrawer;
import 'fake_transaction_repository.dart';
import 'test_app.dart';

// Amounts are made up.

TransactionModel tx(
  double amount,
  DateTime date, {
  TransactionType type = TransactionType.expense,
  double? fee,
  double? interest,
}) => TransactionModel(
  id: '$amount-$date-$type',
  description: 'x',
  amount: amount,
  type: type,
  categoryId: 'food',
  date: date,
  account: Account.mpesa,
  fee: fee,
  interest: interest,
);

SpendingAverage? average(
  List<TransactionModel> list,
  DateTime from,
  DateTime to, {
  DateTime? now,
}) => SpendingAverage.between(
  transactions: list,
  from: from,
  to: to,
  now: now ?? DateTime(2026, 12, 20, 15),
);

/// A 0-shilling-effect start of history, so ranges aren't shortened.
final oldIncome = tx(1, DateTime(2026, 1, 1), type: TransactionType.income);

void main() {
  test('a full month: total over its days, and exactly one month', () {
    final a = average(
      [
        oldIncome,
        tx(1000, DateTime(2026, 11, 1)),
        tx(2000, DateTime(2026, 11, 30, 23, 59)),
        tx(9999, DateTime(2026, 12, 1)),
        tx(9999, DateTime(2026, 10, 31, 23, 59)),
      ],
      DateTime(2026, 11, 1),
      DateTime(2026, 11, 30),
    )!;
    expect(a.total, 3000);
    expect(a.days, 30);
    expect(a.spendingDays, 2);
    expect(a.perDay, 100);
    expect(a.perWeek, 700);
    expect(a.perMonth, closeTo(3000, 1e-6));
    expect(a.monthIsEstimate, isFalse);
    expect(a.startsLate, isFalse);
  });

  test('several months, part of one included', () {
    // September, October and half of November.
    final a = average(
      [oldIncome, tx(5000, DateTime(2026, 10, 5))],
      DateTime(2026, 9, 1),
      DateTime(2026, 11, 15),
    )!;
    expect(a.months, closeTo(2.5, 1e-9));
    expect(a.perMonth, closeTo(2000, 1e-6));
  });

  test('days to come are not counted, today is', () {
    final a = average(
      [oldIncome, tx(2000, DateTime(2026, 12, 3))],
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 31),
    )!;
    expect(a.lastDay, DateTime(2026, 12, 20));
    expect(a.days, 20);
    expect(a.perDay, 100);
    expect(a.perMonth, closeTo(3100, 1e-6)); // at this pace
    expect(a.monthIsEstimate, isTrue);
    expect(a.weekIsEstimate, isFalse);
  });

  test('days before the first transaction are not counted', () {
    final list = [tx(500, DateTime(2026, 12, 16, 9))];
    final a = average(list, DateTime(2026, 1, 1), DateTime(2026, 12, 31))!;
    expect(a.firstDay, DateTime(2026, 12, 16));
    expect(a.startsLate, isTrue);
    expect(a.days, 5);
    expect(a.perDay, 100);
    expect(a.weekIsEstimate, isTrue);

    expect(average(list, DateTime(2026, 11), DateTime(2026, 11, 30)), isNull);
    expect(average([], DateTime(2026, 11), DateTime(2026, 11, 30)), isNull);
  });

  test('same spending rules as the rest of the app', () {
    final day = DateTime(2026, 11, 10, 12);
    final a = average(
      [
        oldIncome,
        tx(500, day, fee: 10),
        tx(100, day, type: TransactionType.refund),
        tx(1000, day, type: TransactionType.debtRepayment, interest: 30),
        tx(2000, day, type: TransactionType.transfer),
        tx(3000, day, type: TransactionType.savingsContribution),
        tx(4000, day, type: TransactionType.income),
      ],
      day,
      day,
    )!;
    expect(a.days, 1);
    expect(a.total, 440); // 500 + 10 fee + 30 interest - 100 refund
  });

  testWidgets('opens from the menu; period can be changed; amounts hide',
      (tester) async {
    final now = DateTime.now();
    final lastMonth = DateTime(now.year, now.month - 1);
    final lastMonthDays = DateTime(now.year, now.month, 0).day;
    final privacy =
        SavingsPrivacyController(store: MemorySavingsPrivacyStore(false));
    await pumpApp(
      tester,
      savingsPrivacy: privacy,
      repository: FakeTransactionRepository([
        tx(100.0 * lastMonthDays, lastMonth),
        tx(50.0 * now.day, DateTime(now.year, now.month, now.day)),
      ]),
    );
    await openMenu(tester);
    await tapInDrawer(tester, 'Average spending');

    String shown(String key) =>
        tester.widget<Text>(find.byKey(Key('average-$key'))).data!;
    expect(shown('day'), 'KSh 50.00'); // this month, so far

    await tester.tap(find.text('Last month'));
    await tester.pumpAndSettle();
    expect(shown('day'), 'KSh 100.00');
    expect(shown('week'), 'KSh 700.00');
    expect(shown('month'), shown('total'));

    await tester.tap(find.text('Custom…'));
    await tester.pumpAndSettle();
    expect(find.byType(DateRangePickerDialog), findsOneWidget);
    // Cancelling keeps the period that was showing.
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(shown('day'), 'KSh 100.00');

    await privacy.toggleBalances();
    await tester.pumpAndSettle();
    expect(shown('day'), 'KSh ••••');
    expect(shown('total'), 'KSh ••••');
  });

  testWidgets('a custom range is used', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await pumpApp(
      tester,
      repository: FakeTransactionRepository([
        tx(1, DateTime(now.year - 1), type: TransactionType.income),
        tx(300, today),
      ]),
    );
    await openMenu(tester);
    await tapInDrawer(tester, 'Average spending');
    await tester.tap(find.text('Custom…'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(DateRangePickerDialog))).pop(
      DateTimeRange(
        start: DateTime(today.year, today.month, today.day - 2),
        end: today,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('· 3 days'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('average-day'))).data,
      'KSh 100.00',
    );
    expect(find.text('Estimate at this pace'), findsNWidgets(2));
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('large amounts fit a narrow phone, text x$scale',
        (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = TransactionStore(
        FakeTransactionRepository([tx(123456.78, DateTime.now())]),
      );
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: AverageSpendingScreen(store: store),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('average-month')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
