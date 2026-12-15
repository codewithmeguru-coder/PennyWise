import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennywise/models/transaction_model.dart';
import 'package:pennywise/runway/runway_plan.dart';

import 'fake_runway.dart';
import 'fake_transaction_repository.dart';
import 'test_app.dart';

/// A finished "Make it last" plan used to turn all of Home red: its "New
/// plan" button asked for endless width, and the page broke on scrolling
/// to it or on the next new transaction.
void main() {
  for (final spent in [200.0, 5000.0]) {
    testWidgets('Home works with an ended plan (spent $spent)', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);

      final today = DateTime.now();
      TransactionModel tx(String id, TransactionType type, double amount,
              int daysAgo, String category) =>
          TransactionModel(
            id: id,
            description: id,
            amount: amount,
            type: type,
            categoryId: category,
            date: DateTime(today.year, today.month, today.day - daysAgo, 9),
            account: Account.mpesa,
          );
      final repo = FakeTransactionRepository([
        tx('pay', TransactionType.income, 1000, 9, 'salary'),
        tx('lunch', TransactionType.expense, spent, 7, 'food'),
      ]);
      await pumpApp(
        tester,
        repository: repo,
        runway: FakeRunwayRepository(RunwayPlan(
          incomeIds: ['pay'],
          endDay: DateTime(today.year, today.month, today.day - 2),
        )),
      );
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('New plan'),
        200,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // A new transaction rebuilds Home.
      await repo.add(tx('bus', TransactionType.expense, 50, 0, 'transport'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.byKey(const Key('runway-result')), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
    });
  }
}
