import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/export/zip.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/attendance_screen.dart';
import 'package:swimbase/screens/club_screen.dart';
import 'package:swimbase/screens/training_plan_screen.dart';
import 'package:swimbase/screens/training_plan_upload_screen.dart';
import 'package:swimbase/settings/app_settings.dart';
import 'package:swimbase/training_plan.dart';
import 'package:swimbase/training_plan_excel.dart';

import 'support/pretend_supabase.dart';

// The coaches' training plan: reading the PDF, the page, the link and the
// switch on the dashboard, and the question after attendance. The plan is
// made up.

/// A page with one week's table, laid out as a PDF gives it: each cell in
/// the middle of its row.
List<List<Object>> _page(
  String heading,
  List<String> days,
  Map<(String, String), List<List<String>>> groups,
) {
  final words = <List<Object>>[
    ['Team plan 2027', 30, 570, 90],
    [heading, 30, 540, 300],
    ['Group', 35, 510, 30],
    for (final (i, d) in days.indexed) [d, 120 + 110 * i, 510, 50],
  ];
  var middle = 460.0;
  for (final MapEntry(key: (name, under), value: cells) in groups.entries) {
    words
      ..add([name, 35, middle + 5, 50])
      ..add([under, 35, middle - 7, 40]);
    for (final (i, lines) in cells.indexed) {
      for (final (n, line) in lines.indexed) {
        words.add([
          line,
          120 + 110 * i,
          middle + (lines.length - 1) * 5.5 - 11 * n,
          95,
        ]);
      }
    }
    middle -= 70;
  }
  return [
    ...words,
    ['1 / 2', 700, 20, 20],
  ];
}

final _pdf = jsonEncode([
  _page(
    'Week 1: January 4 to 9 Time trial on Saturday',
    ['Monday 4', 'Tuesday 5', 'Saturday 9'],
    {
      ('Marlins', 'Seniors'): [
        [
          'Technique 3,700 m',
          'Hold 14 strokes a',
          'length with strong push-',
          'offs.',
        ],
        ['Aerobic 4,000 m', 'Even pace.'],
        ['Meet', 'Race the 200.'],
      ],
      ('Guppies', 'Devs'): [
        ['Technique 1,000-1,300 m', 'Long glides.'],
        ['No training'],
        ['Easy 800 m optional', 'Play and relays.'],
      ],
    },
  ),
  _page(
    'Week 2: January 11 to 16',
    ['Monday 11', 'Tuesday 13', 'Saturday 16'],
    {
      ('Marlins', 'Easy week'): [
        ['Easy 2,000 m', 'Loosen up.'],
        ['No training'],
        ['No training'],
      ],
      ('Guppies', 'Devs'): [
        ['Easy 900 m', 'Kick with a board.'],
        ['No training'],
        ['No training'],
      ],
    },
  ),
]);

/// A small Excel file with these words on its only sheet.
Uint8List _excel(List<List<String>> rows) => makeZip({
  'xl/workbook.xml': '<workbook xmlns:r="r"><sheets><sheet name="A" r:id="a"/></sheets></workbook>',
  'xl/_rels/workbook.xml.rels': '<Relationships><Relationship Id="a" Target="worksheets/sheet1.xml"/></Relationships>',
  'xl/worksheets/sheet1.xml':
      '<worksheet><sheetData>${[
        for (final r in rows) '<row>${[for (final c in r) '<c t="inlineStr"><is><t>$c</t></is></c>'].join()}</row>',
      ].join()}</sheetData></worksheet>',
});

Membership _member(String role) => Membership(
  clubId: 'club-$role',
  clubName: 'Bluefin Competitive Swim Club of the Bay',
  clubStatus: 'approved',
  role: role,
  canCreateGroups: role == 'head_coach',
  canMoveSwimmers: role == 'head_coach',
);
final _head = _member('head_coach');
final _assistant = _member('assistant_coach');

final _today = dateOnly();
DateTime _day(int n) => DateTime(_today.year, _today.month, _today.day + n);

Map<String, dynamic> _plan(
  String group,
  DateTime day,
  String focus, {
  int? from,
  int? to,
  bool optional = false,
  bool changed = false,
  String goal = 'Hold 14 strokes a length with strong push-offs.',
}) => {
  ...PlanDay(
    day: day,
    focus: focus,
    from: from,
    to: to ?? from,
    optional: optional,
    goal: goal,
  ).toRow(group),
  'changed_at': changed ? '2027-01-01T00:00:00Z' : null,
  'before': null,
};

const _groups = [
  {'id': 'g5', 'name': 'Marlins (Competitive Seniors)', 'level': 5},
  {'id': 'g2', 'name': 'Guppies (Devs 1)', 'level': 2},
];

/// Monday 4 January 2027.
final _monday = DateTime(2027, 1, 4);
DateTime _jan(int d) => DateTime(2027, 1, d);

void _fillPlanPage() {
  tables['groups'] = _groups;
  functions['training_plan_span'] = [
    {'first_day': '2027-01-04', 'last_day': '2027-06-30'},
  ];
  tables['training_plan_days'] = [
    _plan('g5', _jan(4), 'Technique', from: 3700),
    _plan('g5', _jan(5), 'Aerobic', from: 4000, changed: true),
    _plan('g5', _jan(6), 'Race pace', from: 3000),
    _plan('g5', _jan(9), 'Meet', goal: 'Race the 200.'),
    _plan('g2', _jan(4), 'Technique', from: 1000, to: 1300),
    _plan('g2', _jan(9), 'Easy', from: 800, optional: true),
  ];
  tables['training_swum'] = [
    {
      'group_id': 'g5',
      'day': '2027-01-04',
      'metres_from': 3700,
      'metres_to': 3700,
      'note': null,
    },
    {
      'group_id': 'g5',
      'day': '2027-01-05',
      'metres_from': 3200,
      'metres_to': 3200,
      'note': 'Thunder, out of the water for 20 minutes',
    },
  ];
  tables['training_plan_weeks'] = [
    {'monday': '2027-01-04', 'note': 'Time trial on Saturday'},
  ];
  functions['club_playday'] = [
    {
      'team_id': 't',
      'goal': 60,
      'always_fun': false,
      'percent': 57,
      'group_ids': ['g5'],
      'group_names': ['Marlins (Competitive Seniors)'],
      'saturday': '2027-01-09',
    },
  ];
}

/// Today's training on the dashboard: the Marlins twice, the Guppies once.
void _fillDashboard() {
  Map<String, dynamic> session(
    String id,
    String group,
    String name,
    String start,
    String end, {
    int marked = 0,
    String? cancelled,
  }) => {
    'session_id': id,
    'group_id': group,
    'group_name': name,
    'group_level': 5,
    'session_date': dbDate(_today),
    'start_time': start,
    'end_time': end,
    'marked': marked,
    'swimmers': 20,
    'status': cancelled == null ? 'scheduled' : 'cancelled',
    'cancel_reason': cancelled,
  };
  functions['club_attendance_overview'] = [
    session('am', 'g5', 'Marlins', '00:00:00', '00:01:00', marked: 18),
    session('pm', 'g5', 'Marlins', '00:01:00', '23:59:00'),
    session('dev', 'g2', 'Guppies', '23:58:00', '23:59:00'),
  ];
  functions['club_attendance_summary'] = <Object>[];
  functions['training_plan_span'] = [
    {'first_day': dbDate(_day(-3)), 'last_day': dbDate(_day(60))},
  ];
  tables['training_plan_days'] = [
    _plan('g5', _today, 'Technique', from: 3700),
    _plan(
      'g2',
      _today,
      'Easy',
      from: 1000,
      to: 1300,
      goal: 'Long glides off every wall.',
    ),
  ];
}

Future<void> _show(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(390, 3000),
  double text = 1,
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(dark ? Brightness.dark : Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: home,
    ),
  );
  await settle(tester);
  expect(tester.takeException(), isNull);
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await settle(tester);
  expect(tester.takeException(), isNull);
}

Finder _rich(String words) => find.textContaining(words, findRichText: true);

const _sizes = [
  (320.0, 1.0, false),
  (360.0, 1.5, true),
  (820.0, 1.3, false),
  (1000.0, 1.5, false),
  (1440.0, 1.0, true),
];

void main() {
  setUpAll(() async {
    await startPretendSupabase();
    final inter = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/Inter-$weight.ttf').readAsBytesSync();
      inter.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await inter.load();
  });
  setUp(() {
    clearPretendSupabase();
    AppSettings.planOnToday.value = false;
  });

  group('Reading the PDF', () {
    final plan = parseTrainingPlan(_pdf);
    PlanDay of(String group, int day) => plan.groups
        .firstWhere((g) => g.name == group)
        .days
        .firstWhere((d) => d.day == _jan(day));

    test('groups, days, metres and goals', () {
      expect(plan.weeks, 2);
      expect(plan.goals, 7);
      expect(plan.first, _jan(4));
      expect(plan.last, _jan(16));
      expect(
        [for (final g in plan.groups) (g.name, g.otherName)],
        [('Marlins', 'Seniors'), ('Guppies', 'Devs')],
      );
      final monday = of('Marlins', 4);
      expect(monday.title, 'Technique, 3,700 m');
      expect(monday.goal, 'Hold 14 strokes a length with strong push-offs.');
      expect(of('Marlins', 9).metres, isNull);
      expect(of('Guppies', 4).metres, '1,000-1,300 m');
      expect(of('Guppies', 9).optional, isTrue);
      expect(of('Marlins', 11).easyWeek, isTrue);
      expect(of('Guppies', 11).easyWeek, isFalse);
    });

    test('week notes, days without training, and a wrong date', () {
      expect(plan.weekNotes, {_jan(4): 'Time trial on Saturday'});
      expect(plan.noTraining, [_jan(12), _jan(16)]);
      expect(plan.problems, ['Week 2: "Tuesday 13" should be January 12.']);
    });

    test('two groups with the same goals, and a row for each one\'s metres', () {
      // A goals row with its metres rows close under it.
      List<List<Object>> row(
        double y,
        String name,
        List<List<String>> cells,
      ) => [
        [name, 35, y, 80],
        for (final (i, lines) in cells.indexed)
          for (final (n, line) in lines.indexed)
            [line, 160 + 110 * i, y + (lines.length - 1) * 5.4 - 10.8 * n, 90],
      ];
      final p = parseTrainingPlan(
        jsonEncode([
          [
            ['Team plan 2027', 30, 570, 90],
            ['Week 4: January 25 to 30', 30, 540, 150],
            ...row(517, 'Group', [
              for (final d in [
                'Monday 25',
                'Tuesday 26',
                'Wednesday 27',
                'Saturday 30',
              ])
                [d],
            ]),
            ...row(490, 'Marlins + Rays', [
              ['Aerobic', 'Steady swim.'],
              ['Threshold', 'Hold one pace for', '15 m'],
              ['Speed', 'Full rest.'],
              ['Power', 'Short and hard.'],
            ]),
            ...row(465, 'Marlins, easy week', [
              ['4,500 m'],
              ['5,950 m'],
              ['4,500 m'],
              ['5,900 m optional'],
            ]),
            ...row(452, 'Rays', [
              ['3,900 m'],
              ['5,200 m'],
              ['3,900 m'],
              ['5,150 m optional'],
            ]),
            ...row(425, 'Guppies', [
              ['Technique', 'Long glides.'],
              ['Easy', 'Kick.'],
              ['Aerobic', 'Even pace.'],
              ['Meet', 'Race.'],
            ]),
            ...row(405, 'New to racers', [
              ['1,000 to 1,300 m'],
              ['900 m'],
              ['900 m'],
              [],
            ]),
            // Nothing but names where the day is a meet.
            ...row(380, 'Seals + Otters', [
              for (var i = 0; i < 4; i++) ['Meet', 'Race, then swim down.'],
            ]),
            ...row(365, 'Seals', []),
            ...row(352, 'Otters', []),
            ['Technique', 43, 335, 40],
            ['Easy', 95, 335, 20],
            ['Aerobic', 130, 335, 30],
            ['Threshold', 175, 335, 40],
          ],
        ]),
      );
      expect(p.problems, isEmpty);
      String week(String group) => [
        for (final d in p.groups.firstWhere((g) => g.name == group).days)
          '${d.title}${d.optional ? '?' : ''}${d.easyWeek ? '!' : ''}',
      ].join('; ');
      expect(
        week('Marlins'),
        'Aerobic, 4,500 m!; Threshold, 5,950 m!; Speed, 4,500 m!; Power, 5,900 m?!',
      );
      expect(
        week('Rays'),
        'Aerobic, 3,900 m; Threshold, 5,200 m; Speed, 3,900 m; Power, 5,150 m?',
      );
      expect(
        week('Guppies'),
        'Technique, 1,000-1,300 m; Easy, 900 m; Aerobic, 900 m; Meet',
      );
      expect(week('Seals'), 'Meet; Meet; Meet; Meet');
      expect(week('Otters'), week('Seals'));
      expect(p.groups, hasLength(5));
      expect(p.groups[1].days[1].goal, 'Hold one pace for 15 m');
      expect(p.groups[2].otherName, 'New to racers');
    });

    test('a PDF without a plan', () {
      final none = parseTrainingPlan(
        jsonEncode([
          [
            ['Meet results', 30, 500, 80],
          ],
          <Object>[],
        ]),
      );
      expect(none.groups, isEmpty);
    });

    test('a plan that goes into the next year', () {
      final p = parseTrainingPlan(
        jsonEncode([
          for (final (heading, day) in [
            ('Week 1: December 28 to January 2', 'Monday 28'),
            ('Week 2: January 4 to 9', 'Monday 4'),
          ])
            [
              ['Plan 2026', 30, 570, 90],
              ..._page(
                heading,
                [day, 'Tuesday', 'Wednesday'],
                {
                  ('Marlins', 'Seniors'): [
                    for (var i = 0; i < 3; i++) ['Easy 900 m', 'Glide.'],
                  ],
                },
              ).skip(1),
            ],
        ]),
      );
      expect(p.first, DateTime(2026, 12, 28));
      expect(p.last, DateTime(2027, 1, 6));
      expect(p.problems, isEmpty);
    });

    test('finds the club\'s groups by name', () {
      const club = [
        (id: 'g5', name: 'Marlins (Seniors)'),
        (id: 'g2', name: 'Devs'),
        (id: 'a', name: 'Squad A'),
        (id: 'b', name: 'Squad B'),
      ];
      String? match(String name, [String? other]) =>
          matchPlanGroup(ParsedPlanGroup(name, other), club);
      expect(match('Marlins', 'Seniors'), 'g5');
      expect(match('Guppies', 'devs'), 'g2');
      expect(match('Squad'), isNull); // could be either
      expect(match('Marlin'), isNull);
    });
  });

  group('The Excel template', () {
    // Our template, filled in and saved by a spreadsheet program.
    final plan = parsePlanExcel(
      File('test/fixtures/training_plan_filled_in.xlsx').readAsBytesSync(),
    )!;

    test('reads what the coach filled in', () {
      expect(plan.groups.map((g) => g.name), [
        'Marlins & Rays (Seniors)',
        'Guppies',
      ]);
      List<Object?> row(PlanDay d) => [
        dbDate(d.day),
        d.title,
        d.optional,
        d.easyWeek,
      ];
      expect(plan.groups.first.days.map(row), [
        ['2027-01-06', 'Technique, 3,700 m', false, false],
        ['2027-01-07', 'Aerobic, 4,000 m', false, false], // a sum
        ['2027-01-09', 'Meet', false, false],
      ]);
      expect(plan.groups.last.days.map(row), [
        ['2027-01-06', 'Technique, 1,000-1,300 m', false, true],
        ['2027-01-07', 'No training', false, true],
        ['2027-01-09', 'Easy, 800 m', true, true],
        ['2027-01-11', 'Hard core', false, false],
        ['2027-01-24', 'Easy, 500 m', false, false],
      ]);
      expect(
        plan.groups.first.days.first.goal,
        'Hold 14 strokes a length with strong push-offs.',
      );
      expect(plan.weeks, 3);
      expect(plan.goals, 7);
      expect(plan.weekNotes, {_jan(11): 'Time trial on Saturday'});
    });

    test('says what could not be read, and where', () {
      expect(plan.problems, [
        startsWith('Row 10 was left out: write the type of training'),
        startsWith('Row 11: the metres "lots" can\'t be read'),
        startsWith('Row 35 was left out: its date can\'t be read'),
        startsWith('Row 36 was left out: Guppies already has'),
      ]);
    });

    test('an empty template has nothing in it', () {
      final bytes = buildPlanTemplate(
        groups: ['Marlins', 'Ñandú "A" <B>'],
        first: _jan(6),
        last: _jan(16),
      );
      final empty = parsePlanExcel(bytes)!;
      expect(empty.groups, isEmpty);
      expect(empty.problems, isEmpty);
    });

    test('other files are not plans', () {
      expect(
        () => parsePlanExcel(Uint8List.fromList(utf8.encode('not a zip'))),
        throwsA(anything),
      );
      expect(
        parsePlanExcel(
          _excel([
            ['Name', 'Age'],
            ['Coral', '12'],
          ]),
        ),
        isNull,
      );
    });

    test('a coach\'s own sheet, with dates as text', () {
      final own = parsePlanExcel(
        _excel([
          ['Our plan'],
          ['Goal', 'Training', 'Date', 'Group'],
          for (final date in [
            '2027-01-04',
            'January 5, 2027',
            'Wed 6 Jan 2027',
            '25/01/2027',
            '01/26/2027',
            '02/03/2027', // February or March?
            '31/02/2027',
          ])
            ['Glide.', 'Easy', date, 'Marlins'],
        ]),
      )!;
      expect(own.groups.single.days.map((d) => dbDate(d.day)), [
        '2027-01-04',
        '2027-01-05',
        '2027-01-06',
        '2027-01-25',
        '2027-01-26',
      ]);
      expect(own.problems, hasLength(2));
    });
  });

  test('Metres as coaches type them', () {
    expect(parseMetres('3,200'), (from: 3200, to: 3200));
    expect(parseMetres(' 3200 m'), (from: 3200, to: 3200));
    expect(parseMetres('1,000 - 1,300'), (from: 1000, to: 1300));
    expect(parseMetres('0'), (from: 0, to: 0));
    for (final bad in ['', 'lots', '1300-1000', '-5', '370000']) {
      expect(parseMetres(bad), isNull, reason: bad);
    }
  });

  test('Week totals leave out Saturday and optional days', () {
    final plan = [
      PlanDay(day: _jan(4), focus: 'Easy', from: 1000, to: 1300),
      PlanDay(day: _jan(5), focus: 'Easy', from: 900, to: 900, optional: true),
      PlanDay(day: _jan(6), focus: 'Meet'),
      PlanDay(day: _jan(9), focus: 'Easy', from: 800, to: 800),
    ];
    expect(plannedMetres(plan), (from: 1000, to: 1300));
    expect(
      swumMetres([
        for (final d in [4, 5, 9])
          SwumDay(groupId: 'g', day: _jan(d), from: 1100, to: 1100),
      ], plan),
      (from: 1100, to: 1100),
    );
  });

  test('Where the plan is', () {
    final last = DateTime(2027, 6, 30);
    expect(
      planProgress(_monday, last, _jan(2)),
      startsWith('26 weeks, starts'),
    );
    expect(planProgress(_monday, last, _jan(10)), 'Week 1 of 26');
    expect(planProgress(_monday, last, last), 'Week 26 of 26');
    expect(
      planProgress(_monday, last, DateTime(2027, 7)),
      contains('Finished'),
    );
    expect(weekDates(DateTime(2027, 5, 31)), 'May 31 to June 5');
  });

  group('Training plan page', () {
    setUp(_fillPlanPage);
    Widget page([Membership? club, DateTime? today]) =>
        TrainingPlanScreen(club: club ?? _head, today: today ?? _jan(6));

    for (final (width, text, dark) in _sizes) {
      testWidgets('Fits: $width wide, text x$text', (tester) async {
        await _show(
          tester,
          page(),
          size: Size(width, 3000),
          text: text,
          dark: dark,
        );
        expect(find.text('Week 1'), findsOneWidget);
        expect(find.text('Time trial on Saturday'), findsOneWidget);
        expect(find.text('Swam 3,200 m of 4,000 m, changed'), findsOneWidget);
        expect(_rich('6,900 m of 10,700 m'), findsOneWidget);
        expect(_rich('57% of the 60% goal'), findsOneWidget);
        // The day is beside the week on wide screens, else on its own page.
        expect(
          find.text('Wednesday, January 6'),
          width >= 900 ? findsOneWidget : findsNothing,
        );
        await _tap(tester, find.text('Aerobic'));
        expect(find.text('Tuesday, January 5'), findsOneWidget);
        expect(find.text('Changed by a coach'), findsOneWidget);
        expect(
          find.text('Thunder, out of the water for 20 minutes'),
          findsOneWidget,
        );
        await _tap(tester, find.text('Change this day'));
        await tester.pageBack();
        await settle(tester);
        await _tap(tester, find.text('Swam 3,200 m'));
        await tester.pageBack();
        await settle(tester);
        if (width < 900) {
          await tester.pageBack();
          await settle(tester);
        }
        await _tap(tester, find.text('All groups this week'));
        expect(find.text('Race the 200.'), findsOneWidget);
        await tester.pageBack();
        await settle(tester);
        await _tap(tester, find.text('See all 26 weeks'));
        expect(find.text('Week 26'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Buttons are big enough and can be read', (tester) async {
      for (final dark in [false, true]) {
        await _show(tester, page(), dark: dark);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('Opens on the plan\'s first week before it starts, and '
        'changes weeks', (tester) async {
      await _show(tester, page(null, DateTime(2026, 12, 20)));
      expect(find.text('January 4 to 9'), findsOneWidget);
      // Nothing swum yet: only what is planned.
      expect(find.text('Planned this week'), findsOneWidget);
      expect(find.text('Play day'), findsNothing);
      await _tap(tester, find.byTooltip('Week after'));
      expect(find.text('Week 2'), findsOneWidget);
      expect(find.text('January 11 to 16'), findsOneWidget);
      await _tap(tester, find.text('See all 26 weeks'));
      await _tap(tester, find.text('Week 4'));
      expect(find.text('January 25 to 30'), findsOneWidget);
    });

    for (final width in [390.0, 1440.0]) {
      testWidgets(
        'Picking a group changes the days and the total, $width wide',
        (tester) async {
          tables['training_swum'] = [];
          await _show(
            tester,
            page(null, DateTime(2027)),
            size: Size(width, 2000),
          );
          Future<void> pick(String from, String to) async {
            await _tap(tester, find.text(from).first);
            await _tap(tester, find.text(to).last);
          }

          if (find.text('Aerobic').evaluate().isEmpty) {
            await pick(
              _groups.last['name']! as String,
              _groups.first['name']! as String,
            );
          }
          expect(_rich('10,700 m'), findsOneWidget);
          await pick(
            _groups.first['name']! as String,
            _groups.last['name']! as String,
          );
          expect(find.text('Aerobic'), findsNothing);
          expect(_rich('10,700 m'), findsNothing);
          expect(_rich('1,000-1,300 m'), findsWidgets);
          await pick(
            _groups.last['name']! as String,
            _groups.first['name']! as String,
          );
          expect(_rich('10,700 m'), findsOneWidget);
        },
      );
    }

    testWidgets('A coach changes a day', (tester) async {
      functions['change_training_plan_day'] = null;
      await _show(tester, page(_assistant));
      expect(find.byTooltip('Upload a plan'), findsNothing);
      await _tap(tester, find.text('Race pace'));
      await _tap(tester, find.text('Change this day'));
      final metres = find.widgetWithText(TextField, 'Metres in the whole day');
      await tester.enterText(metres, '12-');
      await _tap(tester, find.text('Save'));
      expect(called, isNot(contains('change_training_plan_day')));
      await tester.enterText(metres, '3,500');
      await _tap(tester, find.text('Save'));
      expect(sent['change_training_plan_day'], {
        'p_group_id': 'g5',
        'p_day': '2027-01-06',
        'p_focus': 'Race pace',
        'p_metres_from': 3500,
        'p_metres_to': 3500,
        'p_optional': false,
        'p_goal': 'Hold 14 strokes a length with strong push-offs.',
      });
      expect(find.text('Change this day'), findsOneWidget); // back on the day
    });

    testWidgets('Days to come can\'t have metres swum', (tester) async {
      await _show(tester, page());
      await _tap(tester, find.text('Meet'));
      expect(find.text('Write down what you swam'), findsNothing);
      await tester.pageBack();
      await settle(tester);
      await _tap(tester, find.text('Race pace'));
      await _tap(tester, find.text('Write down what you swam'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Metres in the whole day'),
        '2800',
      );
      functions['save_training_swum'] = null;
      await _tap(tester, find.text('Save'));
      expect(sent['save_training_swum'], {
        'p_group_id': 'g5',
        'p_day': '2027-01-06',
        'p_metres_from': 2800,
        'p_metres_to': 2800,
        'p_note': '',
      });
    });

    testWidgets('No plan yet', (tester) async {
      functions['training_plan_span'] = [
        {'first_day': null, 'last_day': null},
      ];
      tables['training_plan_days'] = [];
      await _show(tester, page(), size: const Size(320, 2000), text: 1.5);
      expect(find.text('Upload a plan'), findsOneWidget);
      expect(find.text('Nothing planned'), findsNWidgets(6));
      await tester.pumpWidget(const SizedBox());
      await _show(tester, page(_assistant));
      expect(find.text('Upload a plan'), findsNothing);
      expect(find.text('No training plan yet'), findsOneWidget);
    });
  });

  group('Uploading', () {
    final filledIn = File('test/fixtures/training_plan_filled_in.xlsx');
    setUp(() {
      tables['groups'] = _groups;
      functions['training_plan_span'] = [
        {'first_day': null, 'last_day': null},
      ];
    });
    Widget page() =>
        UploadPlanScreen(club: _head, today: DateTime(2026, 12, 30));

    for (final (width, text, dark) in _sizes) {
      testWidgets('Fits: $width wide, text x$text', (tester) async {
        pickPlanExcel = () async => (name: 'photo.xlsx', bytes: Uint8List(9));
        await _show(
          tester,
          page(),
          size: Size(width, 3000),
          text: text,
          dark: dark,
        );
        await _tap(tester, find.text('Upload the filled-in template'));
        expect(find.textContaining('That file can\'t be read'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      });
    }

    testWidgets('The template starts next Monday, with the club\'s groups', (
      tester,
    ) async {
      (String, Uint8List)? saved;
      savePlanFile = (name, bytes, type) async => saved = (name, bytes);
      await _show(tester, page());
      expect(find.text('Starts Monday, January 4'), findsOneWidget);
      expect(find.text('Ends Saturday, March 27, 2027'), findsOneWidget);
      await _tap(tester, find.text('Get the template'));
      expect(saved!.$1, 'Training plan from 2027-01-04.xlsx');
      final text = latin1.decode(saved!.$2);
      expect(text, contains('Marlins (Competitive Seniors)'));
      expect(parsePlanExcel(saved!.$2)!.groups, isEmpty);
    });

    testWidgets('The next template starts after the plan there is', (
      tester,
    ) async {
      functions['training_plan_span'] = [
        {'first_day': '2027-01-04', 'last_day': '2027-06-30'},
      ];
      await _show(tester, page());
      expect(find.text('Starts Monday, July 5'), findsOneWidget);
    });

    testWidgets('A filled-in template is checked, then saved', (tester) async {
      functions['save_training_plan'] = 8;
      pickPlanExcel = () async =>
          (name: 'plan.xlsx', bytes: filledIn.readAsBytesSync());
      await _show(tester, page());
      await _tap(tester, find.text('Upload the filled-in template'));
      expect(find.text('7 daily goals'), findsOneWidget);
      expect(find.textContaining('Row 10 was left out'), findsOneWidget);
      await _tap(tester, find.text('Save the plan'));
      final days = sent['save_training_plan']!['p_days'] as List;
      expect(days, hasLength(5)); // only the Guppies have the same name
      expect(days.first, {
        'group_id': 'g2',
        'day': '2027-01-06',
        'focus': 'Technique',
        'metres_from': 1000,
        'metres_to': 1300,
        'optional': false,
        'goal': 'Long glides.',
        'easy_week': true,
      });
      expect(find.byType(CheckPlanScreen), findsNothing);
    });

    testWidgets('An empty template, and picking nothing', (tester) async {
      pickPlanExcel = () async => null;
      await _show(tester, page());
      await _tap(tester, find.text('Upload the filled-in template'));
      expect(find.text('That didn\'t work'), findsNothing);
      pickPlanExcel = () async => (
        name: 'plan.xlsx',
        bytes: buildPlanTemplate(
          groups: ['Marlins'],
          first: _jan(4),
          last: _jan(9),
        ),
      );
      await _tap(tester, find.text('Upload the filled-in template'));
      expect(find.textContaining('Fill in the template first'), findsOneWidget);
    });
  });

  group('Checking an upload', () {
    setUp(() {
      tables['groups'] = _groups;
      functions['save_training_plan'] = 12;
    });
    Widget check() => CheckPlanScreen(
      club: _head,
      plan: parseTrainingPlan(_pdf),
      fileName: 'Team plan for the first half of the year.pdf',
    );

    for (final (width, text, dark) in _sizes) {
      testWidgets('Fits: $width wide, text x$text', (tester) async {
        await _show(
          tester,
          check(),
          size: Size(width, 3000),
          text: text,
          dark: dark,
        );
        expect(find.text('2 weeks'), findsOneWidget);
        expect(find.text('7 daily goals'), findsOneWidget);
        expect(find.textContaining('"Tuesday 13"'), findsOneWidget);
        await _tap(tester, find.text('Look through the weeks'));
        expect(find.text('Long glides.'), findsOneWidget);
        await _tap(tester, find.byTooltip('Week after'));
        expect(find.text('Loosen up.'), findsOneWidget);
      });
    }

    testWidgets('Saves every day under the club\'s groups', (tester) async {
      await _show(tester, check());
      await _tap(tester, find.text('Save the plan'));
      final saved = sent['save_training_plan']!;
      expect(saved['p_club_id'], _head.clubId);
      final days = (saved['p_days'] as List).cast<Map<String, dynamic>>();
      expect(days, hasLength(12));
      expect(days.map((d) => d['group_id']).toSet(), {'g5', 'g2'});
      expect(saved['p_weeks'], [
        {'monday': '2027-01-04', 'note': 'Time trial on Saturday'},
      ]);
    });

    testWidgets('A group left out is not saved', (tester) async {
      tables['groups'] = [_groups.first];
      await _show(tester, check());
      expect(find.text('Leave out'), findsOneWidget);
      await _tap(tester, find.text('Save the plan'));
      final days = sent['save_training_plan']!['p_days'] as List;
      expect(days.map((d) => (d as Map)['group_id']).toSet(), {'g5'});
    });
  });

  group('Dashboard', () {
    setUp(_fillDashboard);

    for (final (width, text, dark) in _sizes) {
      testWidgets('Link and switch fit: $width wide, text x$text', (
        tester,
      ) async {
        await _show(
          tester,
          ClubScreen(club: _head),
          size: Size(width, 3000),
          text: text,
          dark: dark,
        );
        // Off until the coach turns it on.
        expect(find.text('Technique, 3,700 m'), findsNothing);
        // At the right of the Today card.
        final card = tester.getRect(
          find
              .ancestor(of: find.text("Today"), matching: find.byType(Card))
              .first,
        );
        final knob = tester.getRect(find.byType(Switch));
        expect(card.right - knob.right, lessThan(24));
        await _tap(tester, find.byType(Switch));
        // Once for the Marlins, who train twice today.
        expect(find.text('Technique, 3,700 m'), findsOneWidget);
        expect(find.text('Easy, 1,000-1,300 m'), findsOneWidget);
        expect(find.text('Long glides off every wall.'), findsOneWidget);
        await _tap(tester, find.byType(Switch));
        expect(find.text('Easy, 1,000-1,300 m'), findsNothing);

        final link = find.text('Training plan');
        final above = width < 760 ? 'Records and rankings' : 'Leaderboards';
        expect(
          tester.getTopLeft(link).dy,
          greaterThan(tester.getTopLeft(find.text(above)).dy),
        );
        await _tap(tester, link);
        expect(find.byType(TrainingPlanScreen), findsOneWidget);
      });
    }

    testWidgets('The switch is easy to tap and to read', (tester) async {
      AppSettings.planOnToday.value = true;
      for (final dark in [false, true]) {
        await _show(tester, ClubScreen(club: _head), dark: dark);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('Before the plan can be read, nothing changes', (tester) async {
      functions['training_plan_span'] = Exception();
      AppSettings.planOnToday.value = true;
      await _show(tester, ClubScreen(club: _head));
      expect(find.text('Training plan'), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Technique, 3,700 m'), findsNothing);
      expect(find.text('Marlins'), findsNWidgets(2));
    });

    testWidgets('No plan yet, and a plan that is over', (tester) async {
      functions['training_plan_span'] = [
        {'first_day': null, 'last_day': null},
      ];
      await _show(tester, ClubScreen(club: _head));
      expect(find.text('Upload your plan'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      await tester.pumpWidget(const SizedBox());
      functions['training_plan_span'] = [
        {'first_day': dbDate(_day(-30)), 'last_day': dbDate(_day(-1))},
      ];
      await _show(tester, ClubScreen(club: _assistant));
      expect(find.textContaining('Finished'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
    });

    testWidgets('A plan that hasn\'t started says when', (tester) async {
      AppSettings.planOnToday.value = true;
      functions['training_plan_span'] = [
        {'first_day': dbDate(_day(3)), 'last_day': dbDate(_day(60))},
      ];
      tables['training_plan_days'] = [];
      await _show(tester, ClubScreen(club: _head));
      expect(
        find.text('The plan starts ${formatDayShort(_day(3))}.'),
        findsOneWidget,
      );
    });

    testWidgets('Training cancelled one by one for a break is not listed', (
      tester,
    ) async {
      final rows = functions['club_attendance_overview']! as List;
      functions['club_attendance_overview'] = [
        for (final (i, r) in rows.indexed)
          {
            ...r as Map<String, dynamic>,
            'marked': 0,
            'status': 'cancelled',
            'cancel_reason': i == 2
                ? 'Breakers class uses the pool'
                : 'New year break',
          },
      ];
      await _show(tester, ClubScreen(club: _head));
      expect(find.text('Marlins'), findsNothing);
      expect(
        find.text('Cancelled: Breakers class uses the pool'),
        findsOneWidget,
      );
    });
  });

  group('Attendance', () {
    setUp(() {
      _fillDashboard();
      functions['session_roster'] = [
        {
          'swimmer_id': 's1',
          'first_name': 'Coral',
          'last_name': 'Delgado',
          'status': null,
        },
      ];
      functions['save_attendance'] = null;
      functions['save_training_swum'] = null;
    });

    Future<void> take(
      WidgetTester tester,
      int session, {
      double width = 390,
      double text = 1,
    }) async {
      final row = (functions['club_attendance_overview']! as List)[session];
      final club = _head;
      await _show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => AttendanceScreen(
                  club: club,
                  session: SessionOverview.fromRow(row as Map<String, dynamic>),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
        size: Size(width, 1600),
        text: text,
      );
      await _tap(tester, find.text('Open'));
    }

    testWidgets('Shows the plan, then asks what they swam', (tester) async {
      await take(tester, 1, width: 320, text: 1.5);
      expect(find.text('3,700 m'), findsOneWidget);
      expect(find.text('All of the day\'s training together'), findsOneWidget);
      await _tap(tester, find.text('Save'));
      expect(find.text('Did Marlins swim 3,700 m?'), findsOneWidget);
      await _tap(tester, find.text('Yes, as planned'));
      expect(sent['save_training_swum'], {
        'p_group_id': 'g5',
        'p_day': dbDate(_today),
        'p_metres_from': 3700,
        'p_metres_to': 3700,
        'p_note': null,
      });
      expect(find.text('Open'), findsOneWidget); // back where it began
    });

    testWidgets('Different: type the metres', (tester) async {
      await take(tester, 2);
      await _tap(tester, find.text('Save'));
      await _tap(tester, find.text('Different'));
      expect(find.text('Planned: 1,000-1,300 m'), findsOneWidget);
      await _tap(tester, find.text('Save'));
      expect(called, isNot(contains('save_training_swum')));
      await tester.enterText(find.byType(TextField).first, '900');
      await tester.enterText(find.byType(TextField).last, 'Cold water');
      await _tap(tester, find.text('Save'));
      expect(sent['save_training_swum']!['p_metres_to'], 900);
      expect(sent['save_training_swum']!['p_note'], 'Cold water');
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('Closing the question saves attendance only', (tester) async {
      await take(tester, 1);
      await _tap(tester, find.text('Save'));
      await tester.tapAt(const Offset(20, 20));
      await settle(tester);
      expect(called, contains('save_attendance'));
      expect(called, isNot(contains('save_training_swum')));
      expect(find.text('Open'), findsOneWidget);
    });

    for (final (why, session, change) in <(String, int, void Function())>[
      (
        'the morning, with training still to come',
        0,
        () {
          (functions['club_attendance_overview']! as List)[0]['marked'] = 0;
        },
      ),
      (
        'metres already written down',
        1,
        () {
          tables['training_swum'] = [
            {
              'group_id': 'g5',
              'day': dbDate(_today),
              'metres_from': 1,
              'metres_to': 1,
            },
          ];
        },
      ),
      (
        'optional metres',
        1,
        () {
          tables['training_plan_days'] = [
            _plan('g5', _today, 'Easy', from: 900, optional: true),
          ];
        },
      ),
      (
        'a meet',
        1,
        () {
          tables['training_plan_days'] = [_plan('g5', _today, 'Meet')];
        },
      ),
      ('no plan', 1, () => tables['training_plan_days'] = []),
      (
        'attendance taken before',
        1,
        () {
          (functions['club_attendance_overview']! as List)[1]['marked'] = 3;
        },
      ),
    ]) {
      testWidgets('Asks nothing: $why', (tester) async {
        change();
        await take(tester, session);
        await _tap(tester, find.text('Save'));
        expect(find.text('Yes, as planned'), findsNothing);
        expect(find.text('Open'), findsOneWidget);
        expect(called, contains('save_attendance'));
      });
    }
  });
}
