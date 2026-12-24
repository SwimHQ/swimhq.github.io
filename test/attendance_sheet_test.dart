import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/attendance_sheet.dart';
import 'package:swimbase/hytek.dart' show NamedSwimmer;
import 'package:swimbase/screens/import_attendance_screen.dart'
    show countStatuses, uploadSummary;

void main() {
  // A made-up monthly sheet (names invented), read by web/pdf_text.js the
  // same way the app reads it: title "AUGUST 2026", a row of day numbers,
  // a row of weekday letters, numbered swimmer rows, a TOTAL row, and a
  // second page that carries on without the day numbers.
  final pages = pagesFromJson(
    File('test/fixtures/attendance_sheet_made_up.json').readAsStringSync(),
  );
  final sheet = parseAttendanceSheet(pages);

  test('finds the month and the swimmers', () {
    expect(sheet.year, 2026);
    expect(sheet.month, 8);
    expect(
      [for (final r in sheet.rows) r.printedName],
      [
        'Cruz, Ana Marie',
        'Reyes, Ben',
        'Lim Carlo',
        'Santos, Dana',
        'Tan, Eva Grace',
      ],
    );
  });

  test('reads each mark in the right day', () {
    expect(sheet.rows[0].marks, {3: 'P', 4: 'P', 5: 'L/E', 6: 'P', 10: 'H'});
    expect(sheet.rows[2].marks, {4: 'P', 7: 'C'});
    expect(sheet.rows[4].marks, {3: 'P', 7: 'A'});
  });

  test('training days are days someone trained; blanks there are Absent', () {
    expect(sheet.trainingDays, {3, 4, 5, 6, 7});
    expect(sheet.statusesFor(sheet.rows[0], 31), {
      3: 'present',
      4: 'present',
      5: 'late',
      6: 'present',
      7: 'absent',
    });
    expect(sheet.statusesFor(sheet.rows[1], 31), {
      3: 'present',
      4: 'absent',
      5: 'present',
      6: 'early_up',
      7: 'absent',
    });
    // Nobody-marked row: Absent on every training day.
    expect(sheet.statusesFor(sheet.rows[3], 31).values.toSet(), {'absent'});
    // H (holiday) is neither a training day nor an unknown mark.
    expect(sheet.unknownMarks, isEmpty);
  });

  test('marks', () {
    expect(markStatus('P'), 'present');
    expect(markStatus('l/e'), 'late');
    expect(markStatus('E'), 'early_up');
    expect(markStatus('C'), 'competition');
    expect(markStatus('DNF'), 'dnf');
    expect(markStatus('A'), 'absent');
    expect(markStatus('H'), isNull);
    expect(markStatus('?'), isNull);
  });

  test('month from a title or the file name', () {
    expect(findMonthYear('August 2026 - Attendance Varsity 2026.pdf'), (
      2026,
      8,
    ));
    expect(findMonthYear('Attendance Devs - April 2026'), (2026, 4));
    expect(findMonthYear('SEPT 2026'), (2026, 9));
    expect(findMonthYear('Attendance Varsity 2026'), isNull);
    final noTitle = parseAttendanceSheet([
      pages[0].where((w) => w.text != 'AUGUST').toList(),
      pages[1],
    ], fileName: 'Varsity Attendance of April - Attendance Varsity 2026.pdf');
    expect(noTitle.month, 4);
  });

  test('matches "Last, First" and names without a comma', () {
    const swimmers = [
      NamedSwimmer('a', 'Ana Marie', 'Cruz'),
      NamedSwimmer('b', 'Benjamin', 'Reyes'),
      NamedSwimmer('c', 'Carlo', 'Lim'),
    ];
    String? match(int i) => matchSheetRow(sheet.rows[i], swimmers, const {});
    expect(match(0), 'a');
    expect(match(1), isNull); // Ben vs Benjamin: the coach picks.
    expect(match(2), 'c'); // "Lim Carlo": surname first, no comma.
    expect(
      matchSheetRow(sheet.rows[1], swimmers, const {'ben reyes': 'b'}),
      'b',
    );
  });

  test('tidies printed names for the Add swimmer form', () {
    expect(tidyNamePart('DANIEL MIGUEL, P.'), 'Daniel Miguel P.');
    expect(tidyNamePart('CHANCO '), 'Chanco');
    expect(tidyNamePart('Marielle Anne T.'), 'Marielle Anne T.');
    expect(tidyNamePart("O'NEIL-CRUZ"), "O'Neil-Cruz");
  });

  test('plain-words summaries', () {
    expect(
      countStatuses(['present', 'present', 'late', 'absent']),
      '2 Present · 1 Late · 1 Absent',
    );
    expect(
      uploadSummary({'saved': 40, 'kept': 3, 'sessions_added': 2}),
      contains('3 days were already marked'),
    );
  });
}
