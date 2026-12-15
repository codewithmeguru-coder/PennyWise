import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pennywise/accounts/money_account.dart';
import 'package:pennywise/sms/sms_gateway.dart';

import 'fake_accounts.dart';
import 'fake_sms.dart';
import 'test_app.dart';

/// The pop-up for a new SMS can change while another screen is opening or
/// closing. Flutter used to animate it between the screens and hit an
/// error when that happened (see the builder in app.dart).
void main() {
  testWidgets('a new pop-up while a screen opens and closes causes no error',
      (tester) async {
    final sms = FakeSmsGateway(permissionGranted: true);
    await pumpApp(
      tester,
      sms: sms,
      smsSettings: FakeSmsSettings(enabled: true, last: DateTime.now()),
      accounts: FakeAccountRepository(MoneyAccount.starterSet()),
    );

    void receive(String code) => sms.receive(RawSms(
          sender: 'MPESA',
          date: DateTime.now(),
          body: '$code Confirmed.You have received Ksh100.00 from JANE DOE '
              '0721***761 on 13/12/26 at 4:56 PM New M-PESA balance is '
              'Ksh100.00.',
        ));
    final popUp = find.textContaining('New M-Pesa transaction detected');

    receive('ULE0000001');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(popUp, findsWidgets);

    // Settings starts opening...
    await tester.tap(find.byIcon(Icons.settings_outlined).hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // ...a second, identical payment replaces the pop-up...
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
        .removeCurrentSnackBar();
    receive('ULE0000002');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // ...and Back is pressed before Settings has finished opening.
    await tester.binding.handlePopRoute();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.takeException(), isNull);

    await tester.pumpAndSettle();
    // Back on Home.
    expect(find.byIcon(Icons.settings_outlined).hitTestable(), findsOneWidget);
  });
}
