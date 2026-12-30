import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/screens/warm_up_edit_screen.dart';
import 'package:swimbase/screens/warm_up_screen.dart';
import 'package:swimbase/warm_up.dart';

import 'support/pretend_supabase.dart';
import 'support/sample_warm_up.dart';

// The head coach writes the club's own pre-swim warm-up.

WarmUp _own({bool allShort = false}) => WarmUp(
  title: 'Shark warm-up',
  shortMinutes: 4,
  parts: [
    (
      title: 'Wake up',
      minutes: 3,
      moves: [
        const WarmUpMove('Star jumps', '20', short: true),
        WarmUpMove('Big arm swings', '10', short: allShort),
      ],
    ),
    (
      title: 'Go',
      minutes: 2,
      moves: [const WarmUpMove('Frog jumps', '5', short: true)],
    ),
  ],
  notes: const [('Before a race', 'Move 1 only')],
  safety: 'Ask a coach first.',
);

Future<void> _open(
  WidgetTester tester, {
  bool canEdit = true,
  bool coachView = true,
  double width = 320,
}) async {
  tester.view.physicalSize = Size(width, 5000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(),
      home: WarmUpScreen(
        clubId: 'club',
        clubName: 'Sample Club',
        canEdit: canEdit,
        coachView: coachView,
      ),
    ),
  );
  await settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await tester.pumpAndSettle();
}

/// A box to type in, in the open dialog.
Finder _box(int i) => find
    .descendant(of: find.byType(AlertDialog), matching: find.byType(TextField))
    .at(i);

/// The warm-up the app sent when it saved.
Map<String, dynamic> get _sent =>
    sent['set_club_warm_up']!['p_content'] as Map<String, dynamic>;

List<String> _names(int part) => [
  for (final m in (_sent['parts'] as List)[part]['moves'] as List)
    m['name'] as String,
];

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  test('A warm-up is the same after saving and reading', () {
    final json = sampleWarmUp.toJson();
    final again = WarmUp.fromJson(
      jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
    );
    expect(again.toJson(), json);
  });

  testWidgets('Swimmers see their club\'s own warm-up, and no Edit', (
    tester,
  ) async {
    saveSampleWarmUp(_own());
    await _open(tester, canEdit: false, coachView: false);
    expect(reads.single.queryParameters['club_id'], 'eq.club');
    expect(find.text('Shark warm-up'), findsOneWidget);
    expect(find.text('Frog jumps'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // numbers go on through the parts
    expect(find.textContaining('4 min'), findsOneWidget);
    expect(find.textContaining('all 3 moves'), findsOneWidget);
    expect(find.text('Ask a coach first.'), findsOneWidget);
    expect(find.text('Dynamic warm-up'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('With one version there is no short and full', (tester) async {
    saveSampleWarmUp(_own(allShort: true));
    await _open(tester);
    expect(find.text('5 min, 3 moves'), findsOneWidget);
    expect(find.textContaining('filled only'), findsNothing);
  });

  testWidgets('An assistant coach sees who can change it', (tester) async {
    await _open(tester, canEdit: false);
    expect(find.text('The head coach can set it up.'), findsOneWidget);
    saveSampleWarmUp();
    await tester.pumpWidget(const SizedBox());
    await _open(tester, canEdit: false);
    expect(find.text('The head coach can change it.'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('The head coach changes, adds, moves and saves', (tester) async {
    saveSampleWarmUp();
    await _open(tester);
    await _tap(tester, find.text('Edit'));
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed,
      isNull,
    );

    // Change a move and put it in another part.
    await _tap(tester, find.textContaining('2. High knees'));
    await tester.enterText(_box(0), 'High knees');
    await _tap(tester, find.byType(DropdownButtonFormField<int>));
    await _tap(tester, find.text('Open up').last);
    await _tap(tester, find.text('Done'));

    // Remove a move.
    await _tap(tester, find.textContaining('Body wave'));
    await _tap(tester, find.text('Remove'));

    // Add a part; it needs a move before saving.
    await _tap(tester, find.text('Add a part'));
    await tester.enterText(_box(0), 'Breathe');
    await tester.enterText(_box(1), '0');
    await _tap(tester, find.text('Done'));
    expect(find.text('The minutes must be from 1 to 120.'), findsOneWidget);
    await tester.enterText(_box(1), '2');
    await _tap(tester, find.text('Done'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.textContaining('Add a move to "Breathe"'), findsOneWidget);
    expect(called, isEmpty);
    await _tap(tester, find.text('Add a move').last);
    await tester.enterText(_box(0), 'Slow breaths');
    await _tap(tester, find.text('Done'));
    expect(find.text('Fill in both boxes.'), findsOneWidget);
    await tester.enterText(_box(1), '5');
    await _tap(tester, find.text('Done'));

    // Put the new part first.
    for (var i = 0; i < 2; i++) {
      await _tap(tester, find.byTooltip('Change Breathe'));
      await _tap(tester, find.text('Move up'));
    }
    expect(find.text('1. Slow breaths'), findsOneWidget);

    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(sent['set_club_warm_up']!['p_club_id'], 'club');
    expect(
      [for (final p in _sent['parts'] as List) p['title']],
      ['Breathe', 'Warm up', 'Open up'],
    );
    expect(_names(1), ['Skips on the spot']);
    expect(_names(2).last, 'High knees');
    expect(_names(2), isNot(contains('Body wave')));
    expect(find.byType(WarmUpEditScreen), findsNothing);
  });

  testWidgets('Dragging a move changes the order', (tester) async {
    saveSampleWarmUp(_own());
    await _open(tester);
    await _tap(tester, find.text('Edit'));
    final drag = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_handle).first),
    );
    await tester.pump(const Duration(milliseconds: 200));
    for (var i = 0; i < 8; i++) {
      await drag.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('1. Big arm swings'), findsOneWidget);
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(_names(0), ['Big arm swings', 'Star jumps']);
  });

  testWidgets('A note can be changed and removed', (tester) async {
    saveSampleWarmUp(_own());
    await _open(tester);
    await _tap(tester, find.text('Edit'));
    await _tap(tester, find.text('Before a race'));
    await tester.enterText(_box(1), 'Moves 1 and 3');
    await _tap(tester, find.text('Done'));
    expect(find.text('Moves 1 and 3'), findsOneWidget);
    await _tap(tester, find.text('Before a race'));
    await _tap(tester, find.text('Remove'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(_sent['notes'], isEmpty);
  });

  testWidgets('Deleting the warm-up asks first', (tester) async {
    saveSampleWarmUp(_own());
    await _open(tester);
    await _tap(tester, find.text('Edit'));
    await _tap(tester, find.text('Delete the warm-up'));
    expect(called, isEmpty);
    await _tap(tester, find.text('Delete'));
    await settle(tester);
    expect(sent['set_club_warm_up'], {'p_club_id': 'club', 'p_content': null});
  });

  testWidgets('From blank: a failed save stays, and leaving asks first', (
    tester,
  ) async {
    functions['set_club_warm_up'] = Exception();
    await _open(tester);
    await _tap(tester, find.text('Set up the warm-up'));
    await tester.enterText(find.byType(TextField).first, 'Ours');
    await _tap(tester, find.text('Add a part'));
    await tester.enterText(_box(0), 'Start');
    await tester.enterText(_box(1), '5');
    await _tap(tester, find.text('Done'));
    await _tap(tester, find.text('Add a move'));
    await tester.enterText(_box(0), 'Skips');
    await tester.enterText(_box(1), '10');
    await _tap(tester, find.text('Done'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    // One version only, and no safety line or notes, is fine.
    expect(_sent, {
      'title': 'Ours',
      'short_minutes': 1,
      'parts': [
        {
          'title': 'Start',
          'minutes': 5,
          'moves': [
            {'name': 'Skips', 'amount': '10', 'short': false},
          ],
        },
      ],
      'notes': <Object>[],
      'safety': '',
    });
    expect(find.byType(WarmUpEditScreen), findsOneWidget);
    expect(find.text('Ours'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await _tap(tester, find.text('Cancel'));
    expect(find.byType(WarmUpEditScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Leave'));
    expect(find.byType(WarmUpEditScreen), findsNothing);
  });
}
