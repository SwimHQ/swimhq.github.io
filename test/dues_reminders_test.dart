import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/dues.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/dues_screen.dart';

import 'support/pretend_supabase.dart';

// Each club chooses its own dues reminders.

Future<void> _open(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 1400);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(),
      home: DuesScreen(
        club: Membership.fromRow({
          'role': 'head_coach',
          'clubs': {'id': 'club', 'name': 'Bluefin', 'status': 'approved'},
        }),
      ),
    ),
  );
  await settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await settle(tester);
}

void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    functions['dues_settings_get'] = [
      {
        'monthly_fee': 4000,
        'due_day': 5,
        'remind_days_before': 3,
        'remind_days_after': 3,
        'remind_swimmers': false,
        'enabled': true,
        'start_month': '2020-01-01',
        'can_edit': true,
      },
    ];
    functions['dues_fee_types_get'] = <Object>[];
    functions['dues_list'] = <Object>[];
    functions['dues_inactive_list'] = <Object>[];
    functions['dues_remind_days'] = [-3, 3];
  });

  test('The reminders in words', () {
    expect(remindersText([]), 'No reminders are sent.');
    expect(
      remindersText([3, -3]),
      'Parents who haven\'t paid get a reminder 3 days before the due day, '
      'and 3 days after the due day.',
    );
    expect(
      remindersText([14, -7, 0, -1, 7]),
      'Parents who haven\'t paid get a reminder 7 and 1 days before the due '
      'day, on the due day, and 7 and 14 days after the due day.',
    );
    expect(remindDayLabel(-1), '1 day before the due day');
    expect(remindDayLabel(0), 'On the due day');
    expect(remindDayLabel(21), '21 days after the due day');
  });

  testWidgets('Add one, remove one, save', (tester) async {
    await _open(tester);
    expect(find.textContaining('haven\'t paid get a reminder'), findsOneWidget);
    await _tap(tester, find.text('Change'));
    await _tap(tester, find.text('Add a reminder'));
    // Days already chosen are not offered again.
    expect(find.text('3 days after the due day'), findsOneWidget);
    await _tap(tester, find.text('10 days after the due day'));
    await _tap(tester, find.byTooltip('Remove').first);
    expect(find.text('3 days before the due day'), findsNothing);
    await _tap(tester, find.text('Save'));
    expect(sent['save_dues'], {
      'p_club_id': 'club',
      'p_monthly_fee': 4000,
      'p_due_day': 5,
      'p_remind_days': [3, 10],
      'p_remind_swimmers': false,
      'p_enabled': true,
    });
    expect(called, isNot(contains('save_dues_settings')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('No reminders at all', (tester) async {
    functions['dues_remind_days'] = <int>[];
    await _open(tester);
    expect(find.text('No reminders are sent.'), findsOneWidget);
    await _tap(tester, find.text('Change'));
    expect(find.textContaining('None. Parents still see'), findsOneWidget);
    await _tap(tester, find.text('Save'));
    expect(sent['save_dues']!['p_remind_days'], isEmpty);
  });

  testWidgets('Ten is the most', (tester) async {
    functions['dues_remind_days'] = remindDayChoices.take(10).toList();
    await _open(tester);
    await _tap(tester, find.text('Change'));
    expect(find.text('Add a reminder'), findsNothing);
  });

  testWidgets('Before the SQL update there are still two', (tester) async {
    functions['dues_remind_days'] = null;
    await _open(tester);
    await _tap(tester, find.text('Change'));
    expect(find.text('First reminder'), findsOneWidget);
    await _tap(tester, find.text('Save'));
    expect(sent['save_dues_settings']!['p_remind_days_before'], 3);
  });
}
