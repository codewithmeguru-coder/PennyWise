import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pennywise/app.dart';
import 'package:pennywise/security/app_lock_controller.dart';
import 'package:pennywise/privacy/savings_privacy.dart';
import 'package:pennywise/theme/appearance.dart';

import 'fake_accounts.dart';
import 'fake_app_lock.dart';
import 'fake_auth_service.dart';
import 'fake_category_rules.dart';
import 'fake_budget_repository.dart';
import 'fake_category_budget_repository.dart';
import 'fake_avatar.dart';
import 'fake_category_repository.dart';
import 'fake_runway.dart';
import 'fake_sms.dart';
import 'fake_transaction_repository.dart';

/// Pumps the app with fake auth and data (so neither Firebase Auth nor
/// Firestore is needed) and waits for the streams to settle.
Future<FakeTransactionRepository> pumpApp(
  WidgetTester tester, {
  FakeTransactionRepository? repository,
  FakeTransactionRepository Function(String uid)? repositoryForUser,
  FakeBudgetRepository? budgets,
  FakeCategoryBudgetRepository? categoryBudgets,
  FakeCategoryRepository? categories,
  FakeAvatarRepository Function(String uid)? avatars,
  FakePhotoPicker? photoPicker,
  FakeAuthService? auth,
  FakeSmsGateway? sms,
  FakeSmsSettings? smsSettings,
  FakeSmsSettings Function(String uid)? smsSettingsForUser,
  AppLockController? appLock,
  FakeCategoryRuleRepository? categoryRules,
  FakeAccountRepository? accounts,
  AppearanceController? appearance,
  SavingsPrivacyController? savingsPrivacy,
  FakeRunwayRepository? runway,
}) async {
  final repo = repository ?? FakeTransactionRepository(testTransactions());
  final budgetRepo = budgets ?? FakeBudgetRepository();
  await tester.pumpWidget(
    PennyWiseApp(
      authService:
          auth ?? FakeAuthService(signedInAs: FakeAuthService.testUser),
      repositoryForUser: repositoryForUser ?? (_) => repo,
      budgetRepositoryForUser: (_) => budgetRepo,
      categoryBudgetsForUser: (_) =>
          categoryBudgets ?? FakeCategoryBudgetRepository(),
      categoriesForUser: (_) => categories ?? FakeCategoryRepository(),
      avatarForUser: avatars ?? (_) => FakeAvatarRepository(),
      photoPicker: photoPicker ?? FakePhotoPicker(),
      smsGateway: sms ?? FakeSmsGateway(),
      smsSettingsForUser:
          smsSettingsForUser ?? (_) => smsSettings ?? FakeSmsSettings(),
      categoryRulesForUser: (_) =>
          categoryRules ?? FakeCategoryRuleRepository(),
      accountsForUser: (_) => accounts ?? FakeAccountRepository(),
      // No plan unless given, and reminders only recorded (no phone notifications).
      runwayForUser: (_) => runway ?? FakeRunwayRepository(),
      runwayRemindersForUser: (_) => FakeRunwayReminders(),
      // App Lock off, in memory (no secure storage or biometrics in tests).
      appLock: appLock ?? testAppLock(),
      // Light / Dark / System kept in memory, not on the device.
      appearance:
          appearance ?? AppearanceController(store: MemoryAppearanceStore()),
      // Off unless a test turns it on, so amounts show as before.
      savingsPrivacy: savingsPrivacy ??
          SavingsPrivacyController(store: MemorySavingsPrivacyStore(false)),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

/// Scrolls the open screen until [label] is visible, then taps it.
Future<void> scrollAndTap(WidgetTester tester, String label) async {
  // A focused text field keeps scrolling itself back into view; on a phone
  // the keyboard would be dismissed first anyway.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text(label),
    300,
    // The visible screen's list: routes underneath (e.g. the dashboard
    // behind a form) are still in the tree but can't be hit.
    scrollable: find.byType(Scrollable).hitTestable().first,
  );
  await tester.ensureVisible(find.text(label)); // fully, not just partly
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// Scrolls Home down to Recent transactions, which sit below the monthly
/// overview, so the list is built and on screen before checking it.
Future<void> showRecent(WidgetTester tester) async {
  await scrollToTop(tester);
  await tester.scrollUntilVisible(
    find.text('Recent transactions'),
    300,
    scrollable: find.byType(Scrollable).hitTestable().first,
  );
  await tester.drag(
    find.byType(Scrollable).hitTestable().first,
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
  expect(find.text('Recent transactions'), findsOneWidget);
}

/// Scrolls the open screen back to its top, e.g. to read validation errors
/// on the first fields after tapping a button at the bottom of a long form
/// (a lazily built list drops rows that are far off screen).
Future<void> scrollToTop(WidgetTester tester) async {
  await tester.drag(
    find.byType(Scrollable).hitTestable().first,
    const Offset(0, 3000),
  );
  await tester.pumpAndSettle();
}
