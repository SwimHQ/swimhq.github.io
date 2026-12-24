import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/hytek.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/check_times_screen.dart';
import 'package:swimbase/screens/import_results_screen.dart';

import 'support/pretend_supabase.dart';

// Saving an uploaded results PDF: exactly what is sent to the database,
// and what the coach is told afterwards. All names are made up.

const _team = 'XS Swim Club';

final _club = Membership.fromRow({
  'role': 'head_coach',
  'clubs': {'id': 'club', 'name': _team, 'status': 'approved'},
});

Map<String, dynamic> _swimmer(String id, String first, String last) => {
  'id': id,
  'club_id': 'club',
  'first_name': first,
  'last_name': last,
  'birth_date': '2013-01-01',
  'gender': 'male',
  'status': 'active',
};

/// A swim by Paolo Santos, unless told otherwise.
HytekSwim _swim({
  String first = 'Paolo',
  String last = 'Santos',
  String team = _team,
  String? course = 'lcm',
  String stroke = 'free',
  int distance = 50,
  int time = 3000,
  int? seed,
  int? place,
  String? division,
  String? group,
  bool dq = false,
  String? meet,
  DateTime? date,
}) => HytekSwim(
  lastName: last,
  firstName: first,
  age: 13,
  team: team,
  gender: 'male',
  course: course,
  stroke: stroke,
  distance: distance,
  timeCs: dq ? 0 : time,
  eventTitle: '$distance $stroke',
  seedCs: seed,
  place: place,
  division: division,
  eventGroup: group,
  dq: dq,
  meetName: meet,
  date: date,
);

HytekRelay _relay({
  String letter = 'A',
  int time = 12000,
  String? course = 'lcm',
  List<HytekLeg> legs = const [],
  String? meet,
  DateTime? date,
}) => HytekRelay(
  team: _team,
  letter: letter,
  gender: 'male',
  ageGroup: '13-14',
  course: course,
  stroke: 'medley',
  distance: 200,
  legDistance: 50,
  timeCs: time,
  eventTitle: '200 Medley Relay',
  legs: legs,
  meetName: meet,
  date: date,
);

HytekMeet _meet({
  String? name = 'Sample Challenge',
  DateTime? start,
  bool noDate = false,
  DateTime? end,
  List<HytekSwim> swims = const [],
  List<HytekSwim> dqSwims = const [],
  List<HytekRelay> relays = const [],
  bool topTimes = false,
  bool seasonal = false,
}) => HytekMeet(
  meetName: name,
  startDate: noDate ? null : start ?? DateTime(2026, 11, 21),
  endDate: end,
  dateIsGuess: false,
  skippedEvents: const [],
  swims: swims,
  dqSwims: dqSwims,
  relays: relays,
  isTopTimes: topTimes || seasonal,
  isSeasonal: seasonal,
);

/// What the check screen gave back when it closed: true when times were
/// saved. Null while it is open.
bool? _closedWith;

/// Opens the check screen for [meet], the way the Meet Results tab does.
Future<void> _open(WidgetTester tester, HytekMeet meet) async {
  // Tall enough to show every swimmer and relay without scrolling.
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              _closedWith = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => ImportResultsScreen(
                    club: _club,
                    meet: meet,
                    fileName: 'results.pdf',
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await _tap(tester, 'Open');
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await settle(tester);
}

/// Waits until the message at the bottom, which covers the buttons, is
/// gone.
Future<void> _messageGone(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await settle(tester);
  expect(find.byType(SnackBar), findsNothing);
}

/// From step 1 to step 3 (relays), where the Save button is.
Future<void> _toLastStep(WidgetTester tester) async {
  await tester.tap(find.textContaining('Next: check'));
  await settle(tester);
  await tester.tap(find.textContaining('Next: relays'));
  await settle(tester);
}

/// Opens the check screen, goes through the steps and taps [button].
Future<void> _save(WidgetTester tester, HytekMeet meet, String button) async {
  await _open(tester, meet);
  await _toLastStep(tester);
  await _tap(tester, button);
}

/// The rows the app sent with its last call to [function].
List<Object?> _rows(String function, [String key = 'p_rows']) =>
    sent[function]![key] as List<Object?>;

Finder _says(String text) => find.textContaining(text);

void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    _closedWith = null;
    tables['swimmers'] = [
      _swimmer('s1', 'Paolo', 'Santos'),
      _swimmer('s2', 'Miko', 'Reyes'),
    ];
    tables['clubs'] = [
      {
        'team_names': [_team],
      },
    ];
    functions['import_swim_results'] = {'added': 1, 'import_id': 'i1'};
  });

  group('One meet', () {
    testWidgets('sends the times, seeds, places and DQs', (tester) async {
      functions['set_seed_times'] = 1;
      functions['set_result_places'] = 2;
      functions['save_dq_swims'] = 1;
      await _save(
        tester,
        _meet(
          end: DateTime(2026, 11, 22),
          swims: [
            _swim(seed: 3100, place: 1, division: 'A', group: 'Boys 13-14'),
            // No seed and no place, but its age group is still sent.
            _swim(
              first: 'Miko',
              last: 'Reyes',
              course: 'scm',
              stroke: 'back',
              distance: 100,
              time: 7000,
              group: 'Boys 13-14',
            ),
            // Nothing but the time.
            _swim(stroke: 'fly', time: 3500),
          ],
          dqSwims: [
            _swim(stroke: 'breast', seed: 4000, group: 'Boys 13-14', dq: true),
          ],
        ),
        'Save 3 times',
      );

      // The upload itself goes first; the rest is added to it.
      expect(called, [
        'import_swim_results',
        'set_seed_times',
        'set_result_places',
        'save_dq_swims',
      ]);
      // People are saved in A-Z order of their printed names.
      expect(sent['import_swim_results'], {
        'p_club_id': 'club',
        'p_meet_name': 'Sample Challenge',
        'p_swim_date': '2026-11-21',
        'p_end_date': '2026-11-22',
        'p_file_name': 'results.pdf',
        'p_aliases': isEmpty,
        'p_relays': isEmpty,
        'p_rows': [
          {
            'swimmer_id': 's2',
            'course': 'scm',
            'stroke': 'back',
            'distance': 100,
            'time_cs': 7000,
          },
          {
            'swimmer_id': 's1',
            'course': 'lcm',
            'stroke': 'free',
            'distance': 50,
            'time_cs': 3000,
          },
          {
            'swimmer_id': 's1',
            'course': 'lcm',
            'stroke': 'fly',
            'distance': 50,
            'time_cs': 3500,
          },
        ],
      });
      expect(sent['set_seed_times'], {
        'p_club_id': 'club',
        'p_swim_date': '2026-11-21',
        'p_end_date': '2026-11-22',
        'p_rows': [
          {
            'swimmer_id': 's1',
            'course': 'lcm',
            'stroke': 'free',
            'distance': 50,
            'time_cs': 3000,
            'seed_cs': 3100,
          },
        ],
      });
      expect(sent['set_result_places'], {
        'p_club_id': 'club',
        'p_swim_date': '2026-11-21',
        'p_end_date': '2026-11-22',
        'p_rows': [
          {
            'swimmer_id': 's2',
            'course': 'scm',
            'stroke': 'back',
            'distance': 100,
            'time_cs': 7000,
            'place': null,
            'division': null,
            'event_group': 'Boys 13-14',
          },
          {
            'swimmer_id': 's1',
            'course': 'lcm',
            'stroke': 'free',
            'distance': 50,
            'time_cs': 3000,
            'place': 1,
            'division': 'A',
            'event_group': 'Boys 13-14',
          },
        ],
      });
      expect(sent['save_dq_swims'], {
        'p_club_id': 'club',
        'p_import_id': 'i1',
        'p_meet_name': 'Sample Challenge',
        'p_swim_date': '2026-11-21',
        'p_end_date': '2026-11-22',
        'p_rows': [
          {
            'swimmer_id': 's1',
            'course': 'lcm',
            'stroke': 'breast',
            'distance': 50,
            'seed_cs': 4000,
            'event_group': 'Boys 13-14',
          },
        ],
      });
      expect(_says('Places read for 1 swims; 2 updated.'), findsOneWidget);
      expect(_says('1 DQ swim saved'), findsOneWidget);
    });

    testWidgets('with only times makes no other calls', (tester) async {
      await _save(tester, _meet(swims: [_swim()]), 'Save 1 time');
      expect(called, ['import_swim_results']);
      expect(sent['import_swim_results']!['p_end_date'], isNull);
      expect(_says('No places (1st, 2nd...) were found'), findsOneWidget);
    });

    testWidgets('uses the name and pool the coach filled in', (tester) async {
      await _open(tester, _meet(name: null, swims: [_swim(course: null)]));
      await _tap(tester, 'Next: check 1 swimmer');
      expect(find.text('Type the meet name.'), findsOneWidget);
      await _messageGone(tester);
      await tester.enterText(find.byType(TextField), '  Typed Meet ');
      await _tap(tester, 'Next: check 1 swimmer');
      expect(find.text('Pick long course or short course.'), findsOneWidget);
      await _messageGone(tester);
      await _tap(tester, 'SCM (25 m pool)');
      await _toLastStep(tester);
      await _tap(tester, 'Save 1 time');
      expect(sent['import_swim_results']!['p_meet_name'], 'Typed Meet');
      expect(
        _rows('import_swim_results').single,
        containsPair('course', 'scm'),
      );
    });

    testWidgets('without a date can\'t go on', (tester) async {
      await _open(tester, _meet(noDate: true, swims: [_swim()]));
      await _tap(tester, 'Next: check 1 swimmer');
      expect(find.text('Pick the date of the meet.'), findsOneWidget);
      expect(find.text('Next: check 1 swimmer'), findsOneWidget);
      expect(called, isEmpty);
    });

    testWidgets('leaves out other teams and swimmers not ticked', (
      tester,
    ) async {
      await _open(
        tester,
        _meet(
          swims: [
            _swim(),
            _swim(first: 'Miko', last: 'Reyes', time: 3300),
            _swim(first: 'Other', last: 'Kid', team: 'Rival Swim Team'),
          ],
        ),
      );
      // Untick Miko.
      await tester.tap(_says('Miko Reyes (13)'));
      await settle(tester);
      await _toLastStep(tester);
      await _tap(tester, 'Save 1 time');
      expect(
        _rows('import_swim_results').single,
        containsPair('swimmer_id', 's1'),
      );
    });

    testWidgets('skips a ticked swimmer who isn\'t in the app', (tester) async {
      await _open(
        tester,
        _meet(
          swims: [_swim(first: 'New', last: 'Kid')],
        ),
      );
      await tester.tap(_says('New Kid (13)'));
      await settle(tester);
      await _toLastStep(tester);
      expect(find.text('No times to save yet'), findsOneWidget);
      await _tap(tester, 'No times to save yet');
      expect(called, isEmpty);
    });

    testWidgets('remembers a name the coach linked by hand', (tester) async {
      await _open(
        tester,
        _meet(
          swims: [_swim(first: 'Pao', last: 'Santoz')],
        ),
      );
      await tester.tap(_says('Pao Santoz (13)'));
      await settle(tester);
      await _tap(tester, 'Next: check 1 swimmer');
      await _tap(tester, 'Same as...');
      await _tap(tester, 'Santos, Paolo');
      await _tap(tester, 'Next: relays (0)');
      await _tap(tester, 'Save 1 time');
      expect(
        _rows('import_swim_results').single,
        containsPair('swimmer_id', 's1'),
      );
      expect(_rows('import_swim_results', 'p_aliases'), [
        {'name_key': nameKeyOf('Pao', 'Santoz'), 'swimmer_id': 's1'},
      ]);
    });
  });

  group('When something goes wrong', () {
    /// A meet that needs every kind of call.
    final everything = _meet(
      swims: [_swim(seed: 3100, place: 1)],
      dqSwims: [_swim(stroke: 'breast', dq: true)],
    );

    testWidgets('a failed upload says why and can be tried again', (
      tester,
    ) async {
      functions['import_swim_results'] = Exception();
      await _save(tester, everything, 'Save 1 time');
      expect(find.text('import_swim_results is broken'), findsOneWidget);
      expect(called, ['import_swim_results']); // nothing after it
      expect(find.byType(AlertDialog), findsNothing);
      expect(_closedWith, isNull);
      await _messageGone(tester);

      functions['import_swim_results'] = {'added': 1, 'import_id': 'i1'};
      await _tap(tester, 'Save 1 time');
      expect(find.text('Results saved'), findsOneWidget);
    });

    testWidgets('failed seeds, places and DQs don\'t undo the upload', (
      tester,
    ) async {
      functions['set_seed_times'] = Exception();
      functions['set_result_places'] = Exception();
      functions['save_dq_swims'] = Exception();
      await _save(tester, everything, 'Save 1 time');
      // Each one is still tried after another failed.
      expect(called, [
        'import_swim_results',
        'set_seed_times',
        'set_result_places',
        'save_dq_swims',
      ]);
      expect(find.text('Results saved'), findsOneWidget);
      expect(_says('Seed times couldn\'t be saved'), findsOneWidget);
      expect(_says('Places (1st, 2nd...) couldn\'t be saved'), findsOneWidget);
      expect(_says('DQ swims couldn\'t be saved'), findsOneWidget);
      await _tap(tester, 'OK');
      expect(_closedWith, isTrue);
    });
  });

  group('What the coach is told', () {
    testWidgets('counts the new, old and skipped times', (tester) async {
      functions['import_swim_results'] = {
        'added': 3,
        'new_pbs': 2,
        'already_saved': 1,
        'skipped': 4,
        'relays_added': 1,
        'relays_already_saved': 2,
        'import_id': 'i1',
      };
      await _save(tester, _meet(swims: [_swim()]), 'Save 1 time');
      expect(find.text('Results saved'), findsOneWidget);
      expect(_says('3 times saved, including 2 new PBs.'), findsOneWidget);
      expect(_says('1 was already saved, so it was left'), findsOneWidget);
      expect(_says('4 not kept'), findsOneWidget);
      expect(_says('1 relay saved.'), findsOneWidget);
      expect(_says('2 relays were already saved.'), findsOneWidget);
      expect(_says('you can undo this upload'), findsOneWidget);
      await _tap(tester, 'OK');
      expect(_closedWith, isTrue);
    });

    testWidgets('says when there was nothing new', (tester) async {
      functions['import_swim_results'] = {
        'added': 0,
        'already_saved': 2,
        'import_id': 'i1',
      };
      await _save(tester, _meet(swims: [_swim()]), 'Save 1 time');
      expect(find.text('Nothing new to save'), findsOneWidget);
      expect(_says('2 were already saved, so they were left'), findsOneWidget);
      expect(_says('you can undo this upload'), findsNothing);
      await _tap(tester, 'OK');
      expect(_closedWith, isFalse);
    });

    testWidgets('opens Check times for a time that looks wrong', (
      tester,
    ) async {
      // Faster than the world record.
      tables['swim_results'] = [
        {
          'id': 'r1',
          'swimmer_id': 's1',
          'course': 'lcm',
          'stroke': 'free',
          'distance': 50,
          'time_cs': 1900,
          'swim_date': '2026-11-21',
          'meet_name': 'Sample Challenge',
          'created_at': '2026-11-21T00:00:00Z',
          'import_id': 'i1',
        },
      ];
      await _save(tester, _meet(swims: [_swim(time: 1900)]), 'Save 1 time');
      expect(_says('1 time looks wrong'), findsOneWidget);
      await _tap(tester, 'Check times');
      expect(find.byType(CheckTimesScreen), findsOneWidget);
      expect(_closedWith, isTrue);
    });
  });

  group('Relays', () {
    final legs = [
      HytekLeg(1, 'Santos', 'Paolo', 13),
      HytekLeg(2, 'Reyes', 'Miko', 14),
      HytekLeg(3, 'Santoz', 'Pao', 13),
      HytekLeg(4, 'Kid', 'New', 13),
    ];

    testWidgets('sends each swimmer, and remembers one picked by hand', (
      tester,
    ) async {
      functions['import_swim_results'] = {'relays_added': 1, 'import_id': 'i1'};
      await _open(tester, _meet(relays: [_relay(legs: legs)]));
      await _toLastStep(tester);
      await _tap(tester, 'Pao Santoz (13)');
      await _tap(tester, 'Santos, Paolo');
      await _tap(tester, 'Save 1 relay');
      expect(called, ['import_swim_results']);
      expect(_rows('import_swim_results'), isEmpty);
      expect(_rows('import_swim_results', 'p_relays'), [
        {
          'course': 'lcm',
          'stroke': 'medley',
          'distance': 200,
          'leg_distance': 50,
          'gender': 'male',
          'age_group': '13-14',
          'relay_letter': 'A',
          'time_cs': 12000,
          'legs': [
            {'leg': 1, 'swimmer_id': 's1', 'name': 'Paolo Santos', 'age': 13},
            {'leg': 2, 'swimmer_id': 's2', 'name': 'Miko Reyes', 'age': 14},
            {'leg': 3, 'swimmer_id': 's1', 'name': 'Pao Santoz', 'age': 13},
            // Not in the app: the printed name is kept.
            {'leg': 4, 'swimmer_id': null, 'name': 'New Kid', 'age': 13},
          ],
        },
      ]);
      expect(_rows('import_swim_results', 'p_aliases'), [
        {'name_key': nameKeyOf('Pao', 'Santoz'), 'swimmer_id': 's1'},
      ]);
      await _tap(tester, 'OK');
      expect(_closedWith, isTrue); // a relay alone counts as saved
    });

    testWidgets('leaves out an unticked relay, and swimmers not printed', (
      tester,
    ) async {
      await _open(
        tester,
        _meet(
          swims: [_swim()],
          relays: [
            _relay(),
            _relay(letter: 'B', time: 13000),
          ],
        ),
      );
      await _toLastStep(tester);
      await tester.tap(_says('$_team B'));
      await settle(tester);
      // The first swimmer of relay A.
      await tester.tap(find.text('Tap to choose').first);
      await settle(tester);
      await _tap(tester, 'Reyes, Miko');
      await _tap(tester, 'Save 1 time and 1 relay');
      final relay =
          _rows('import_swim_results', 'p_relays').single
              as Map<String, dynamic>;
      expect(relay['relay_letter'], 'A');
      // Only the swimmer the coach chose, under the name in the app.
      expect(relay['legs'], [
        {'leg': 1, 'swimmer_id': 's2', 'name': 'Miko Reyes', 'age': null},
      ]);
      // No name was printed, so there is none to remember.
      expect(_rows('import_swim_results', 'p_aliases'), isEmpty);
    });
  });

  group('Top Times report', () {
    testWidgets('sends each time with its own meet and day', (tester) async {
      await _save(
        tester,
        _meet(
          name: 'Top Times',
          topTimes: true,
          swims: [
            _swim(
              seed: 3100,
              place: 1,
              meet: 'June Cup',
              date: DateTime(2026, 6, 6),
            ),
            _swim(stroke: 'fly', meet: 'May Cup', date: DateTime(2026, 5, 5)),
          ],
          relays: [_relay(meet: 'July Cup', date: DateTime(2026, 7, 7))],
        ),
        'Save 2 times and 1 relay',
      );
      // Seeds, places and DQs are only for one meet's results.
      expect(called, ['import_swim_results']);
      final upload = sent['import_swim_results']!;
      expect(upload['p_meet_name'], 'Top Times');
      // From the oldest to the newest, relays too.
      expect(upload['p_swim_date'], '2026-05-05');
      expect(upload['p_end_date'], '2026-07-07');
      expect(
        [
          for (final r in _rows('import_swim_results'))
            ((r as Map)['meet_name'], r['swim_date']),
        ],
        [('June Cup', '2026-06-06'), ('May Cup', '2026-05-05')],
      );
      expect(
        _rows('import_swim_results', 'p_relays').single,
        allOf(
          containsPair('meet_name', 'July Cup'),
          containsPair('swim_date', '2026-07-07'),
        ),
      );
      expect(_says('No places'), findsNothing);
    });

    testWidgets('has no last day when every swim is on one day', (
      tester,
    ) async {
      await _save(
        tester,
        _meet(
          topTimes: true,
          swims: [_swim(meet: 'June Cup', date: DateTime(2026, 6, 6))],
        ),
        'Save 1 time',
      );
      expect(sent['import_swim_results']!['p_swim_date'], '2026-06-06');
      expect(sent['import_swim_results']!['p_end_date'], isNull);
    });
  });

  group('Seasonal report', () {
    HytekMeet season() => _meet(
      seasonal: true,
      start: DateTime(2026, 6, 6),
      end: DateTime(2026, 11, 22),
      swims: [
        _swim(
          first: 'Pao',
          last: 'Santoz',
          meet: 'June Cup',
          date: DateTime(2026, 6, 6),
        ),
        _swim(
          first: 'Pao',
          last: 'Santoz',
          time: 2900,
          // Cut short, the way the report prints long names.
          meet: 'Sample Challenge Invitati',
          date: DateTime(2026, 11, 22),
        ),
      ],
    );

    /// Links the printed name by hand, then saves both times.
    Future<void> saveSeason(WidgetTester tester) async {
      await _open(tester, season());
      await tester.tap(_says('Pao Santoz (13)'));
      await settle(tester);
      await _tap(tester, 'Next: check 1 swimmer');
      await _tap(tester, 'Same as...');
      await _tap(tester, 'Santos, Paolo');
      await _tap(tester, 'Next: relays (0)');
      await _tap(tester, 'Save 2 times');
    }

    List<Map<String, dynamic>> uploads() => [
      for (final c in calls)
        if (c.name == 'import_swim_results') c.sent,
    ];

    testWidgets('saves each meet on its own, under a name already saved', (
      tester,
    ) async {
      tables['result_imports'] = [
        {
          'meet_name': 'Sample Challenge Invitational',
          'swim_date': '2026-11-21',
          'end_date': '2026-11-23',
        },
      ];
      functions['import_swim_results'] = (Map<String, dynamic> sent) => {
        'added': 1,
        'new_pbs': 1,
        'import_id': 'upload of ${sent['p_meet_name']}',
      };
      await saveSeason(tester);
      final [june, sample] = uploads();
      expect(june['p_meet_name'], 'June Cup');
      expect(june['p_swim_date'], '2026-06-06');
      expect(june['p_end_date'], isNull);
      expect(june['p_rows'], [
        {
          'swimmer_id': 's1',
          'course': 'lcm',
          'stroke': 'free',
          'distance': 50,
          'time_cs': 3000,
          'meet_name': 'June Cup',
          'swim_date': '2026-06-06',
        },
      ]);
      expect(sample['p_meet_name'], 'Sample Challenge Invitational');
      expect(sample['p_swim_date'], '2026-11-21');
      expect(sample['p_end_date'], '2026-11-23');
      expect(
        (sample['p_rows'] as List).single,
        allOf(
          containsPair('meet_name', 'Sample Challenge Invitational'),
          containsPair('swim_date', '2026-11-22'),
        ),
      );
      // The linked name only needs remembering once.
      expect(june['p_aliases'], hasLength(1));
      expect(sample['p_aliases'], isEmpty);
      expect(called, isNot(contains('undo_result_import')));
      expect(
        _says('2 times saved from 2 meets, including 2 new PBs.'),
        findsOneWidget,
      );
    });

    testWidgets('leaves no empty upload for a meet with nothing new', (
      tester,
    ) async {
      functions['import_swim_results'] = (Map<String, dynamic> sent) => {
        'added': sent['p_meet_name'] == 'June Cup' ? 0 : 1,
        'already_saved': sent['p_meet_name'] == 'June Cup' ? 1 : 0,
        'import_id': 'upload of ${sent['p_meet_name']}',
      };
      await saveSeason(tester);
      expect(
        [
          for (final c in calls)
            if (c.name == 'undo_result_import') c.sent,
        ],
        [
          {'p_import_id': 'upload of June Cup'},
        ],
      );
      expect(_says('1 time saved from 1 meet.'), findsOneWidget);
      expect(_says('1 was already saved'), findsOneWidget);
    });

    testWidgets('stops and says why when a meet can\'t be saved', (
      tester,
    ) async {
      functions['import_swim_results'] = (Map<String, dynamic> sent) =>
          sent['p_meet_name'] == 'June Cup'
          ? {'added': 1, 'import_id': 'i1'}
          : Exception();
      await saveSeason(tester);
      expect(uploads(), hasLength(2));
      expect(find.text('import_swim_results is broken'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      // Still open, so the coach can tap Save again.
      expect(_closedWith, isNull);
      expect(find.text('Save 2 times'), findsOneWidget);
    });
  });
}
