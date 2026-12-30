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
import 'support/sample_warm_up.dart';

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

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  testWidgets('Swimmers see both buttons, between training and the week', (
    tester,
  ) async {
    _phone(tester);
    for (final f in ['schedule', 'attendance', 'events']) {
      functions['swimmer_$f'] = <Object>[];
    }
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
      buttons.top,
      greaterThan(tester.getRect(find.byType(NextTrainingCard)).bottom),
    );
    expect(buttons.bottom, lessThan(tester.getRect(find.byType(WeekCard)).top));
  });

  testWidgets('Both buttons still show when Home can\'t load', (tester) async {
    functions['swimmer_schedule'] = Exception();
    await tester.pumpWidget(_family('swimmer'));
    await settle(tester);
    expect(find.text('Try again'), findsWidgets);
    expect(find.text('Race pace'), findsOneWidget);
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
      _app(
        Scaffold(
          body: SwimmerShortcuts(
            swimmer: _swimmer,
            clubId: 'club',
            clubName: 'Sample Club',
          ),
        ),
      ),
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

  for (final dark in [false, true]) {
    testWidgets('The warm-up lists every move, dark: $dark', (tester) async {
      _phone(tester);
      saveSampleWarmUp();
      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(dark ? Brightness.dark : Brightness.light),
          home: Scaffold(
            body: SwimmerShortcuts(
              swimmer: _swimmer,
              clubId: 'club',
              clubName: 'Sample Club',
            ),
          ),
        ),
      );
      await tester.tap(find.text(_warmUp));
      await settle(tester);
      expect(find.byType(WarmUpScreen), findsOneWidget);
      expect(find.text('Sample Club'), findsOneWidget);
      var number = 0;
      for (final part in sampleWarmUp.parts) {
        expect(find.text(part.title), findsOneWidget);
        for (final m in part.moves) {
          number++;
          expect(find.text(m.name), findsOneWidget);
          // Filled circles for the short version, open ones for the rest.
          final circle = tester.widget<Container>(
            find
                .ancestor(
                  of: find.descendant(
                    of: find.ancestor(
                      of: find.text(m.name),
                      matching: find.byType(Row),
                    ),
                    matching: find.text('$number'),
                  ),
                  matching: find.byType(Container),
                )
                .first,
          );
          final filled = (circle.decoration! as BoxDecoration).color != null;
          expect(filled, m.short, reason: 'move $number');
        }
      }
      for (final (time, plan) in sampleWarmUp.notes) {
        expect(find.text(time), findsOneWidget);
        expect(find.text(plan), findsOneWidget);
      }
      expect(find.text(sampleWarmUp.safety), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('No warm-up yet: a pop-up instead of a page', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SwimmerShortcuts(
            swimmer: _swimmer,
            clubId: 'club',
            clubName: 'Sample Club',
          ),
        ),
      ),
    );
    await tester.tap(find.text(_warmUp));
    await settle(tester);
    expect(find.text('Your coach is still warming up!'), findsOneWidget);
    expect(find.text(noWarmUpText), findsOneWidget);
    expect(find.byType(WarmUpScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(noWarmUpText), findsNothing);
  });

  testWidgets('Race pace reads the times and opens the calculator', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SwimmerShortcuts(
            swimmer: _swimmer,
            clubId: 'club',
            clubName: 'Sample Club',
          ),
        ),
      ),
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
