import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/dues.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/dues_screen.dart';

import 'support/pretend_supabase.dart';

// "Inactive" on the Dues list: no dues from one date until the head coach
// or secretary sets the date the swimmer is active again. Names are made up.

final _today = dateOnly();
final _month = firstOfMonth(_today);

Map<String, dynamic> _swimmer(String id, String last, {String? feeName}) => {
  'swimmer_id': id,
  'first_name': 'Sam',
  'last_name': last,
  'group_name': 'Juniors',
  'paid': false,
  'marked_by_name': null,
  'monthly_fee': feeName == null ? 4000 : 0,
  'fee_name': feeName,
};

Map<String, dynamic> _break(
  String id, {
  required DateTime from,
  String? type,
}) => {
  'id': 'break-$id',
  'swimmer_id': id,
  'from_date': dbDate(from),
  'active_on': null,
  'fee_type_id': type,
  'custom_fee': null,
  'care_of': null,
};

Future<void> _open(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 1400);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(Brightness.light),
      home: DuesScreen(
        club: Membership(
          clubId: 'club',
          clubName: 'Bluefin',
          clubStatus: 'approved',
          role: 'head_coach',
          canCreateGroups: true,
          canMoveSwimmers: true,
        ),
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

Finder _tag(int n) => find.byTooltip('Change fee').at(n);

/// Picks [day] of the month the calendar opens on.
Future<void> _pickDay(WidgetTester tester, String label, String day) async {
  await _tap(tester, find.text(label));
  await _tap(tester, find.text(day).last);
  await _tap(tester, find.text('OK'));
}

void main() {
  setUpAll(() async {
    await startPretendSupabase();
    final font = FontLoader('Inter');
    for (final f in Directory('assets/fonts').listSync()) {
      if (f.path.endsWith('.ttf')) {
        font.addFont(
          Future.value(ByteData.sublistView(File(f.path).readAsBytesSync())),
        );
      }
    }
    await font.load();
  });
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
    functions['dues_fee_types_get'] = [
      {'id': 'varsity', 'name': 'Varsity', 'monthly_fee': 2000, 'swimmers': 1},
    ];
    functions['dues_list'] = [
      _swimmer('a', 'Abad'),
      _swimmer('b', 'Bello', feeName: 'Inactive since 1 Jan 2026'),
    ];
    functions['dues_inactive_list'] = [
      _break('b', from: DateTime(2026), type: 'varsity'),
    ];
    functions['mark_dues_inactive'] = 1;
    functions['change_dues_inactive'] = 1;
    functions['set_swimmer_dues_fee'] = 1;
  });

  testWidgets('mark a swimmer inactive from a date', (tester) async {
    await _open(tester);
    await _tap(tester, _tag(0));
    await _tap(tester, find.text('Inactive'));
    await _pickDay(tester, 'Inactive from', '1');
    expect(find.text(breakEffect(_month, null)), findsOneWidget);
    await _tap(tester, find.text('Save'));
    expect(sent['mark_dues_inactive'], {
      'p_swimmer_ids': ['a'],
      'p_from': dbDate(_month),
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('an inactive swimmer: set the date they are back', (
    tester,
  ) async {
    await _open(tester);
    expect(find.textContaining('Inactive since 1 Jan 2026'), findsOneWidget);
    await _tap(tester, _tag(1));
    expect(find.text('Club fee  ·  ₱4,000'), findsNothing);
    await _pickDay(tester, 'Active again from', '15');
    await _tap(tester, find.text('Save'));
    expect(sent['change_dues_inactive'], {
      'p_ids': ['break-b'],
      'p_active_on': dbDate(DateTime(_today.year, _today.month, 15)),
      'p_from': '2026-01-01',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('the date back must come after the first date', (tester) async {
    functions['dues_inactive_list'] = [
      _break('b', from: DateTime(_today.year, _today.month, 15)),
    ];
    await _open(tester);
    await _tap(tester, _tag(1));
    await _pickDay(tester, 'Active again from', '10');
    await _tap(tester, find.text('Save'));
    expect(find.textContaining('Pick a date after 15 '), findsOneWidget);
    expect(called, isNot(contains('change_dues_inactive')));
  });

  testWidgets('a mistake can be taken back', (tester) async {
    await _open(tester);
    await _tap(tester, _tag(1));
    await _tap(tester, find.text('Remove, it was a mistake'));
    expect(sent['change_dues_inactive'], {
      'p_ids': ['break-b'],
      'p_active_on': null,
      'p_remove': true,
    });
  });

  testWidgets('the fee they go back to starts on their real fee', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, _tag(1));
    await _tap(tester, find.text('Fee when active again'));
    expect(find.text('On hold'), findsNothing);
    await _tap(tester, find.text('Save'));
    expect(sent['set_swimmer_dues_fee']!['p_fee_type_id'], 'varsity');
  });

  testWidgets('many at once leaves out those already inactive', (tester) async {
    await _open(tester);
    await _tap(tester, find.text('Set fee for all 2 shown'));
    expect(find.textContaining('1 of them is inactive'), findsOneWidget);
    await _tap(tester, find.text('Inactive'));
    await _tap(tester, find.text('Save'));
    expect(sent['mark_dues_inactive']!['p_swimmer_ids'], ['a']);
  });

  testWidgets('before the SQL update there is no Inactive choice', (
    tester,
  ) async {
    functions['dues_inactive_list'] = Exception();
    await _open(tester);
    await _tap(tester, _tag(0));
    expect(find.text('On hold'), findsOneWidget);
    expect(find.text('Inactive'), findsNothing);
  });

  test('which months are free', () {
    DuesBreak b(DateTime from, [DateTime? back]) =>
        DuesBreak(id: 'x', swimmerId: 'a', from: from, activeOn: back);
    final jan15 = b(DateTime(2027, 1, 15), DateTime(2027, 3, 10));
    expect(jan15.freeIn(DateTime(2027, 1)), isFalse);
    expect(jan15.freeIn(DateTime(2027, 2)), isTrue);
    expect(jan15.freeIn(DateTime(2027, 3)), isFalse);
    final whole = b(DateTime(2027, 12), DateTime(2028));
    expect(whole.freeIn(DateTime(2027, 12)), isTrue);
    expect(whole.freeIn(DateTime(2028)), isFalse);
    expect(b(DateTime(2027, 1)).freeIn(DateTime(2030, 1)), isTrue);
    // Over: their fee can be changed as usual again.
    expect(jan15.matters(DateTime(2027, 4), DateTime(2027, 4, 2)), isFalse);
    expect(jan15.matters(DateTime(2027, 4), DateTime(2027, 3, 2)), isTrue);
  });

  test('what it does to the dues, in words', () {
    expect(
      breakEffect(DateTime(2027, 1), null),
      'No dues from January 2027, until you set the date they are active '
      'again.',
    );
    expect(
      breakEffect(DateTime(2026, 12, 15), DateTime(2027, 3, 10)),
      'No dues from January 2027 to February 2027. Charged again from March '
      '2027. December 2026 is still charged, because they were active for '
      'part of it.',
    );
    expect(
      breakEffect(DateTime(2027, 1, 5), DateTime(2027, 2, 20)),
      'No month is free: they are active for part of every month.',
    );
  });

  test('what the parent reads', () {
    ChildDues dues(String? back) => ChildDues.fromRow({
      'month': '2027-02-01',
      'due_date': '2027-02-05',
      'monthly_fee': 0,
      'paid': false,
      'inactive_since': '2027-01-15',
      'active_on': back,
    });
    final now = DateTime(2027, 2, 20);
    expect(dues(null).line(now), 'Inactive since 15 Jan 2027');
    expect(dues('2027-03-10').line(now), 'Inactive, active again 10 Mar 2027');
    expect(dues(null).overdue(now), isFalse);
  });
}
