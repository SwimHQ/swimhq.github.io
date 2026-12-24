import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/family_screen.dart';
import 'package:swimbase/screens/race_pace_screen.dart';
import 'package:swimbase/screens/warm_up_screen.dart';
import 'package:swimbase/warm_up.dart';
import 'package:swimbase/widgets/home_overview.dart';
import 'package:swimbase/widgets/swimmer_shortcuts.dart';

import 'support/pretend_supabase.dart';

// The Race pace and Pre-swim warm-up buttons on a swimmer's Home tab, and
// the pages they open. All names are made up.

/// The button's label, with its hyphen that never splits over two lines.
const _warmUp = 'Pre-swim warm\u2011up';

final _swimmer = Swimmer(
  id: 's',
  firstName: 'Mia',
  lastName: 'Santos',
  birthDate: DateTime(2012, 5, 1),
  gender: 'female',
);

SwimResult _swim(String course) => SwimResult(
  id: course,
  swimmerId: 's',
  course: course,
  stroke: 'free',
  distance: 100,
  timeCs: 7000,
  meetName: 'Sample Challenge',
  date: DateTime(2026, 11, 1),
);

Widget _app(Widget home) => MaterialApp(theme: brandTheme(), home: home);

/// The club as someone with [role] sees it.
Widget _family(String role) => _app(
  FamilyScreen(
    club: Membership.fromRow({
      'role': role,
      'clubs': {'id': 'club', 'name': 'Sample Club', 'status': 'approved'},
    }),
    previewSwimmers: [_swimmer],
    previewName: 'Mia Santos',
  ),
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

List<int> _numbers({required bool full}) => [
  for (final p in warmUpFor(full: full))
    for (final m in p.moves) m.number,
];

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  test('18 moves in full and 10 in short, with the same numbers', () {
    expect(_numbers(full: true), [for (var i = 1; i <= 18; i++) i]);
    expect(_numbers(full: false), [1, 3, 4, 5, 6, 10, 11, 12, 16, 17]);
  });

  testWidgets('Swimmers see both buttons, between group and overview', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_family('swimmer'));
    await settle(tester);
    expect(find.text('Race pace'), findsOneWidget);
    expect(find.text(_warmUp), findsOneWidget);
    final buttons = tester.getRect(find.byType(SwimmerShortcuts));
    expect(
      buttons.top,
      greaterThanOrEqualTo(tester.getRect(find.text('No group yet')).bottom),
    );
    expect(
      buttons.bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(HomeOverview)).top),
    );
  });

  testWidgets('Parents see neither button', (tester) async {
    await tester.pumpWidget(_family('parent'));
    await settle(tester);
    expect(find.byType(HomeOverview), findsOneWidget);
    expect(find.text('Race pace'), findsNothing);
    expect(find.text(_warmUp), findsNothing);
  });

  testWidgets('Both buttons fit a 320 px phone, equally wide', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      _app(Scaffold(body: SwimmerShortcuts(swimmer: _swimmer))),
    );
    expect(tester.takeException(), isNull);
    final pace = tester.getRect(find.byType(OutlinedButton).first);
    final warmUp = tester.getRect(find.byType(OutlinedButton).last);
    expect(pace.size, warmUp.size);
    expect(pace.top, warmUp.top);
    expect(pace.left, greaterThanOrEqualTo(0));
    expect(warmUp.right, lessThanOrEqualTo(320));
    expect(
      tester.getRect(find.byIcon(Icons.speed)).bottom,
      lessThanOrEqualTo(tester.getRect(find.text('Race pace')).top),
    );
  });

  testWidgets('The warm-up opens on Short and switches to Full', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      _app(Scaffold(body: SwimmerShortcuts(swimmer: _swimmer))),
    );
    await tester.tap(find.text(_warmUp));
    await tester.pumpAndSettle();
    expect(find.byType(WarmUpScreen), findsOneWidget);
    expect(find.byType(CircleAvatar), findsNWidgets(10));
    expect(find.text(warmUpWhen(full: false)), findsOneWidget);
    expect(find.text('Streamline dead bug, pull the band apart'), findsOne);
    expect(find.text('Thread the needle, then open up'), findsNothing);
    expect(find.text('Quick ankle hops'), findsNothing);
    expect(find.text('Partner claps, you jump'), findsNothing);

    await tester.tap(find.text('Full, 15 min'));
    await tester.pumpAndSettle();
    expect(find.byType(CircleAvatar), findsNWidgets(18));
    expect(find.text(warmUpWhen(full: true)), findsOneWidget);
    expect(find.text('Thread the needle, then open up'), findsOneWidget);
    expect(find.text('Quick ankle hops'), findsOneWidget);
    expect(find.text('Partner claps, you jump'), findsOneWidget);
    expect(find.text('On meet day'), findsOneWidget);
    expect(find.text(warmUpSafety), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Short, 8 min'));
    await tester.pumpAndSettle();
    expect(find.byType(CircleAvatar), findsNWidgets(10));
  });

  testWidgets('Race pace reads the times and opens the calculator', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(Scaffold(body: SwimmerShortcuts(swimmer: _swimmer))),
    );
    await tester.tap(find.text('Race pace'));
    await settle(tester);
    expect(find.byType(RacePaceScreen), findsOneWidget);
    expect(reads.single.path, endsWith('/swim_results'));
    expect(reads.single.queryParameters['swimmer_id'], 'eq.s');
  });

  for (final (courses, opensOn) in [
    (['scm', 'lcm'], 'lcm'),
    (['scm'], 'scm'),
    (<String>[], 'lcm'),
  ]) {
    testWidgets('Race pace with times in $courses opens on $opensOn', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          LoadRacePaceScreen(
            swimmer: _swimmer,
            loader: () async => [for (final c in courses) _swim(c)],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final screen = tester.widget<RacePaceScreen>(find.byType(RacePaceScreen));
      expect(screen.course, opensOn);
    });
  }

  testWidgets('Race pace shows loading, and Try again after a failure', (
    tester,
  ) async {
    var tries = 0;
    await tester.pumpWidget(
      _app(
        LoadRacePaceScreen(
          swimmer: _swimmer,
          loader: () async {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            if (tries++ == 0) throw Exception('offline');
            return [_swim('lcm')];
          },
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(RacePaceScreen), findsOneWidget);
  });
}
