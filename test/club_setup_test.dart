import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/tutorial/club_setup.dart';
import 'package:swimbase/tutorial/club_setup_screen.dart';

Membership club({
  String role = 'head_coach',
  String status = 'pending',
  DateTime? made,
}) => Membership.fromRow({
  'role': role,
  'clubs': {
    'id': 'c',
    'name': 'Test Club',
    'status': status,
    'created_at': made?.toIso8601String(),
  },
});

void main() {
  final day = DateTime.utc(2027, 1, 10);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // No server: everything that asks it fails.
    await Supabase.initialize(
      url: 'http://localhost:1',
      publishableKey: 'test',
      debug: false,
    );
    final inter = FontLoader('Inter');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/Inter-$w.ttf').readAsBytesSync();
      inter.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await inter.load();
  });
  setUp(ClubSetup.forget);

  test('Only the head coach of a newly registered club has to', () {
    bool needed(Membership c, [Map<String, dynamic>? account]) =>
        ClubSetup.needed(c, account, now: day);
    final fresh = day.subtract(const Duration(days: 2));
    expect(needed(club(made: fresh)), isTrue);
    expect(needed(club(made: fresh, status: 'approved')), isTrue);
    expect(needed(club(made: fresh, role: 'assistant_coach')), isFalse);
    // Clubs from before this, and ones that aren't new any more.
    expect(needed(club(made: DateTime.utc(2026, 11, 28))), isFalse);
    expect(
      ClubSetup.needed(club(made: fresh), null, now: DateTime.utc(2027, 6)),
      isFalse,
    );
    // A school admin opens the club: not known when it was made.
    expect(needed(club()), isFalse);
    // Finished, on this or another device.
    expect(
      needed(club(made: fresh), {
        'club_setup': {'c': 'done'},
      }),
      isFalse,
    );
    expect(
      needed(club(made: fresh), {
        'club_setup': {'other': 'done', 'c': 2},
      }),
      isTrue,
    );
  });

  test('Goes on at the step where they stopped', () {
    int step(Object? saved) => ClubSetup.step('c', {'club_setup': saved});
    expect(step(null), 0);
    expect(step({'c': 2}), 2);
    expect(step({'c': 99}), ClubSetup.tourStep);
    expect(step('odd'), 0);
  });

  test('Finished counts even when the account could not be reached', () async {
    final c = club(made: day);
    await ClubSetup.finish('c');
    expect(ClubSetup.needed(c, null, now: day), isFalse);
  });

  Future<List<String>> open(
    WidgetTester tester,
    int step, {
    double width = 360,
    double words = 1,
    String status = 'pending',
    List<int>? steps,
  }) async {
    tester.view.physicalSize = Size(width, 760);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = words;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final done = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: ClubSetupScreen(
          club: club(status: status),
          startStep: step,
          onStep: steps?.add,
          onDone: done.add,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    return done;
  }

  for (final (width, words) in [(360.0, 1.0), (360.0, 1.3), (1200.0, 1.0)]) {
    testWidgets('Every step fits (${width.toInt()}px, text x$words)', (
      tester,
    ) async {
      final steps = <int>[];
      final done = await open(
        tester,
        1,
        width: width,
        words: words,
        steps: steps,
      );
      expect(find.text('Step 2 of 4'), findsOneWidget);
      for (final _ in [1, 2]) {
        await tester.drag(find.byType(ListView), const Offset(0, -2000));
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Next'));
        await tester.pump();
      }
      expect(steps, [2, 3]);
      expect(find.text('Step 4 of 4'), findsOneWidget);
      await tester.tap(find.text('Finish'));
      expect(done, ['Test Club']);
    });
  }

  testWidgets('The Hy-Tek step says to include the birthday', (tester) async {
    await open(tester, 2);
    expect(find.text('Tick Include Birth Date.'), findsOneWidget);
    await tester.scrollUntilVisible(find.byType(HytekSample), 200);
    expect(find.text('5/14/2016'), findsOneWidget);
  });

  testWidgets('Parents can be invited only once the club is approved', (
    tester,
  ) async {
    await open(tester, 3);
    expect(find.text('Invite a coach'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump();
    expect(find.text('Opens once SwimHQ approves your club'), findsOneWidget);
    expect(find.text('Open join links'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await open(tester, 3, status: 'approved');
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump();
    expect(find.text('Open join links'), findsOneWidget);
  });

  testWidgets('Without the club loaded there is no way past step 1', (
    tester,
  ) async {
    final done = await open(tester, 0);
    await tester.tap(find.text('Next'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('Step 1 of 4'), findsOneWidget);
    expect(done, isEmpty);
  });
}
