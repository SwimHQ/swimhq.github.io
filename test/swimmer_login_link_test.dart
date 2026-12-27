import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/invite/invite_link.dart';
import 'package:swimbase/screens/home_screen.dart';

import 'support/pretend_supabase.dart';

// A swimmer who signs up from their login link is linked straight away.
// Anyone else who opens it is asked first.

const _code = 'KX7P29QD';
const _signedUpFromLink = {
  'account_type': 'swimmer',
  'invite_code': _code,
  'invite_role': 'swimmer',
};

void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    functions['my_email_verified'] = true;
    functions['is_superadmin'] = false;
    functions['invite_details'] = [
      {'club_name': 'Marlins', 'role': 'swimmer', 'swimmer_name': 'Kai Lim'},
    ];
    functions['redeem_invite_code'] = 'club-1';
  });
  tearDown(() => PendingInvite.current = null);

  Future<void> open(WidgetTester tester, Map<String, dynamic> details) async {
    await tester.runAsync(() => pretendSignIn(details));
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await settle(tester);
  }

  int timesLinked() => called.where((c) => c == 'redeem_invite_code').length;
  final question = find.text('Accept your invite?');

  testWidgets('a new swimmer is linked before confirming their email', (
    tester,
  ) async {
    functions['my_email_verified'] = false;
    PendingInvite.current = const PendingInvite(_code, role: 'swimmer');
    await open(tester, _signedUpFromLink);
    expect(question, findsNothing);
    expect(sent['redeem_invite_code'], {'p_code': _code});
    expect(accountDetails['invite_code'], isNull);
    // They still have to confirm before seeing anything.
    expect(find.text('Confirm your email'), findsOneWidget);

    // Confirming afterwards doesn't use the link a second time.
    functions['my_email_verified'] = true;
    await tester.tap(find.text("I've confirmed"));
    await settle(tester);
    expect(find.text('Confirm your email'), findsNothing);
    expect(question, findsNothing);
    expect(timesLinked(), 1);
  });

  testWidgets('a new swimmer on another device is linked too', (tester) async {
    await open(tester, _signedUpFromLink);
    expect(question, findsNothing);
    expect(timesLinked(), 1);
  });

  testWidgets('a signed-in parent opening the link is asked first', (
    tester,
  ) async {
    PendingInvite.current = const PendingInvite(_code, role: 'swimmer');
    await open(tester, {'account_type': 'parent'});
    expect(question, findsOneWidget);
    expect(
      find.textContaining('Only accept if you are the swimmer'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(timesLinked(), 0);
  });

  testWidgets('a parent account made from a swimmer link is asked first', (
    tester,
  ) async {
    functions['my_email_verified'] = false;
    await open(tester, {..._signedUpFromLink, 'account_type': 'parent'});
    expect(question, findsOneWidget);
    expect(timesLinked(), 0);
  });

  testWidgets('a swimmer opening a different link is asked first', (
    tester,
  ) async {
    PendingInvite.current = const PendingInvite('AAAA2222', role: 'swimmer');
    await open(tester, _signedUpFromLink);
    expect(question, findsOneWidget);
    expect(timesLinked(), 0);
  });

  testWidgets('a parent link still asks, whatever its address says', (
    tester,
  ) async {
    functions['invite_details'] = [
      {'club_name': 'Marlins', 'role': 'parent', 'swimmer_name': 'Kai Lim'},
    ];
    await open(tester, _signedUpFromLink);
    expect(question, findsOneWidget);
    expect(timesLinked(), 0);
  });

  testWidgets('a refused link says why and is not tried again', (tester) async {
    functions['redeem_invite_code'] = Exception('refused');
    await open(tester, _signedUpFromLink);
    expect(find.textContaining('is broken'), findsOneWidget);
    expect(accountDetails['invite_code'], isNull);
  });
}
