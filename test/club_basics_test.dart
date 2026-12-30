import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/club_basics.dart';
import 'package:swimbase/dues.dart';
import 'package:swimbase/open_club.dart';
import 'package:swimbase/screens/club_basics_screen.dart';

import 'support/pretend_supabase.dart';

// The head coach sets the club's time zone and currency.

Future<void> _open(WidgetTester tester, {bool canEdit = true}) async {
  tester.view.physicalSize = const Size(320, 2500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(),
      home: ClubBasicsScreen(clubId: 'club', canEdit: canEdit),
    ),
  );
  await settle(tester);
}

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  test('the database has the same currencies', () {
    final sql = File(
      'supabase/migrations/20261230000130_club_time_zone_and_currency.sql',
    ).readAsStringSync();
    expect(
      [
        for (final m in RegExp(
          r"when '([A-Z]{3})' then '(.+)'",
        ).allMatches(sql))
          (m[1], m[2]),
      ],
      [for (final c in currencies) (c.code, c.symbol)],
    );
  });

  test('money is in the open club\'s currency', () async {
    tables['clubs'] = [
      {'id': 'club', 'timezone': 'Asia/Kuala_Lumpur', 'currency': 'MYR'},
    ];
    expect(formatMoney(3000), '₱3,000');
    OpenClub.enter('club');
    await OpenClub.ready();
    expect(formatMoney(150.5), 'RM150.50');
    expect(formatMoney(150, 'SGD'), r'S$150');
    OpenClub.leave('club');
    expect(formatMoney(3000), '₱3,000');
  });

  test('typed amounts, with or without a currency', () {
    expect(parseMoney('RM 1,500'), 1500);
    expect(parseMoney(r' S$45.50 '), 45.5);
    expect(parseMoney('₫1,500,000'), 1500000);
    expect(parseMoney('RM-5'), isNull);
    expect(parseMoney('12abc'), isNull);
  });

  testWidgets('starts with the club\'s own and saves changes', (tester) async {
    functions['set_club_basics'] = null;
    tables['clubs'] = [
      {'id': 'club', 'timezone': 'Asia/Manila'}, // before the SQL is run
    ];
    await _open(tester);
    expect(find.text('Philippines'), findsOneWidget);
    expect(find.text('Philippine peso (₱)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('time-zone')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Singapore').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(r'Singapore dollar (S$)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(sent['set_club_basics'], {
      'p_club_id': 'club',
      'p_timezone': 'Asia/Singapore',
      'p_currency': 'SGD',
    });
  });

  testWidgets('a time zone set in another way keeps showing', (tester) async {
    tables['clubs'] = [
      {'id': 'club', 'timezone': 'Asia/Kabul', 'currency': 'USD'},
    ];
    await _open(tester, canEdit: false);
    expect(find.text('Asia/Kabul'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
  });
}
