import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:swimbase/hytek.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/import_results_screen.dart';
import 'package:swimbase/screens/school_import_screen.dart';
import 'package:swimbase/screens/team_bests_screen.dart';

// A pretend Supabase that, like the real one, never sends more than 1000
// rows at once. All names are made up.

/// The rows of each table.
final _tables = <String, List<Map<String, dynamic>>>{};

/// What each database function answers; an [Exception] makes it fail.
final _functions = <String, Object?>{};
final _called = <String>[];

Future<http.Response> _answer(http.Request request) async {
  http.Response json(Object? body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    request: request,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  final name = request.url.pathSegments.last;
  if (request.url.path.contains('/rpc/')) {
    _called.add(name);
    final answer = _functions[name];
    if (answer is Exception) {
      return json({'message': 'seeds are broken', 'code': 'XX000'}, 500);
    }
    return json(answer);
  }
  final query = request.url.queryParameters;
  final offset = int.parse(query['offset'] ?? '0');
  final limit = int.parse(query['limit'] ?? '1000').clamp(0, 1000);
  return json((_tables[name] ?? const []).skip(offset).take(limit).toList());
}

final _club = Membership.fromRow({
  'role': 'head_coach',
  'clubs': {'id': 'club', 'name': 'XS Swim Club', 'status': 'approved'},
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

HytekMeet _meet() => HytekMeet(
  meetName: 'Sample Challenge',
  startDate: DateTime(2026, 11, 21),
  dateIsGuess: false,
  skippedEvents: const [],
  swims: [
    HytekSwim(
      lastName: 'Santos',
      firstName: 'Paolo',
      age: 13,
      team: 'XS Swim Club',
      gender: 'male',
      course: 'lcm',
      stroke: 'free',
      distance: 50,
      timeCs: 3000,
      seedCs: 3100,
      eventTitle: '50 Free',
    ),
  ],
);

/// Lets the pretend server answer, then draws the screen again.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Supabase.initialize(
      url: 'http://localhost',
      publishableKey: 'test',
      httpClient: MockClient(_answer),
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        pkceAsyncStorage: _NoStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
  });
  setUp(() {
    _tables.clear();
    _functions.clear();
    _called.clear();
  });

  testWidgets('Team Rankings counts times after the first 1000', (
    tester,
  ) async {
    _tables['swimmers'] = [_swimmer('s1', 'Paolo', 'Santos')];
    _tables['swim_results'] = [
      for (var i = 0; i < 1201; i++)
        {
          'id': 'r$i',
          'swimmer_id': 's1',
          'course': 'lcm',
          'stroke': 'free',
          'distance': 100,
          // The fastest one comes last.
          'time_cs': i == 1200 ? 5555 : 9000,
          'meet_name': 'Sample Challenge',
          'swim_date': '2026-11-21',
          'created_at': '2026-11-21T00:00:00Z',
        },
    ];
    await tester.pumpWidget(MaterialApp(home: TeamBestsScreen(club: _club)));
    await _settle(tester);
    expect(find.text('55.55'), findsOneWidget);
  });

  testWidgets('School upload finds swimmers after the first 1000', (
    tester,
  ) async {
    _tables['clubs'] = [
      {'id': 'club', 'name': 'XS Swim Club', 'status': 'approved'},
    ];
    _tables['swimmers'] = [
      for (var i = 0; i < 1200; i++) _swimmer('x$i', 'Nobody', 'Number$i'),
      _swimmer('s1', 'Paolo', 'Santos'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: SchoolImportScreen(
          schoolId: 'school',
          schoolName: 'Sample School',
          meet: _meet(),
          fileName: 'results.pdf',
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('1 of its swimmers found in this file'), findsOneWidget);
  });

  Future<void> upload(WidgetTester tester) async {
    _tables['swimmers'] = [_swimmer('s1', 'Paolo', 'Santos')];
    _tables['clubs'] = [
      {
        'team_names': ['XS Swim Club'],
      },
    ];
    _functions['import_swim_results'] = {'added': 1, 'import_id': 'i1'};
    await tester.pumpWidget(
      MaterialApp(
        home: ImportResultsScreen(
          club: _club,
          meet: _meet(),
          fileName: 'results.pdf',
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.text('Next: check 1 swimmer'));
    await _settle(tester);
    await tester.tap(find.text('Next: relays (0)'));
    await _settle(tester);
    await tester.tap(find.text('Save 1 time'));
    await _settle(tester);
    expect(find.text('Results saved'), findsOneWidget);
    expect(_called, contains('set_seed_times'));
  }

  testWidgets('says so when the seed times could not be saved', (tester) async {
    _functions['set_seed_times'] = Exception();
    await upload(tester);
    expect(
      find.textContaining('Seed times couldn\'t be saved'),
      findsOneWidget,
    );
  });

  testWidgets('says nothing about seed times when they were saved', (
    tester,
  ) async {
    _functions['set_seed_times'] = 1;
    await upload(tester);
    expect(find.textContaining('Seed times'), findsNothing);
  });
}

class _NoStorage extends GotrueAsyncStorage {
  const _NoStorage();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> removeItem({required String key}) async {}
  @override
  Future<void> setItem({required String key, required String value}) async {}
}
