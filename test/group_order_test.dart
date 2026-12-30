import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/group_form.dart';
import 'package:swimbase/screens/group_order_screen.dart';
import 'package:swimbase/widgets/common.dart';

import 'support/pretend_supabase.dart';

// Each team puts its groups in its own order and picks its own colours.

List<Group> _groups(Map<String, int> levels) => [
  for (final e in levels.entries) Group(id: e.key, name: e.key, level: e.value),
];

String _text(List<Group> groups) =>
    [for (final g in groups) '${g.name}${g.level}'].join(' ');

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  test('dragging a group gives every group its new level', () {
    final g = _groups({'A': 3, 'B': 2, 'C': 1});
    expect(_text(moveGroup(g, 2, 0)), 'C3 A2 B1');
    expect(_text(moveGroup(g, 0, 2)), 'B3 C2 A1');
    expect(_text(moveGroup(g, 1, 1)), 'A3 B2 C1');
  });

  test('groups that share a level stay together', () {
    final g = _groups({'A': 3, 'B': 2, 'C': 2, 'D': 1});
    expect(_text(moveGroup(g, 3, 0)), 'D3 A2 B1 C1');
    expect(_text(moveGroup(g, 1, 0)), 'B4 A3 C2 D1'); // leaves its level
    expect(_text(moveGroup(g, 2, 0)), 'C4 A3 B2 D1');
    expect(_text(moveGroup(g, 0, 1)), 'B2 A2 C2 D1'); // dropped between them
    expect(_text(shareLevel(g, 2, share: false)), 'A4 B3 C2 D1');
    expect(_text(shareLevel(g, 1, share: true)), 'A2 B2 C2 D1');
  });

  test('colours: ready-made names and own codes', () {
    expect(groupColour('red'), groupColours['red']);
    expect(groupColour('#0047AB'), const Color(0xFF0047AB));
    expect(groupColour('0047ab'), const Color(0xFF0047AB));
    expect(groupColour(null), isNull);
    expect(groupColour('#12'), isNull);
    expect(groupColour('pink-ish'), isNull);
  });

  testWidgets('the page lists the groups, strongest first', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tables['groups'] = [
      {'id': 'b', 'name': 'Bronze', 'level': 1, 'colour': 'bronze'},
      {'id': 'g', 'name': 'Gold', 'level': 2, 'colour': '#0047AB'},
      {'id': 's', 'name': 'Silver', 'level': 1, 'colour': null},
    ];
    var changed = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: GroupOrderScreen(
          club: Membership(
            clubId: 'club',
            clubName: 'Club',
            clubStatus: 'approved',
            role: 'head_coach',
            canCreateGroups: true,
            canMoveSwimmers: true,
          ),
          onChanged: () => changed++,
        ),
      ),
    );
    await settle(tester);
    expect(
      tester.getTopLeft(find.text('Gold')).dy,
      lessThan(tester.getTopLeft(find.text('Bronze')).dy),
    );
    expect(find.text('Same level as Bronze'), findsOneWidget);
    expect(changed, 0);
    await tester.tap(find.byTooltip('Level of Silver'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Put below Bronze'));
    await settle(tester);
    expect(changed, 1);
    expect(find.text('Order saved.'), findsOneWidget);
  });

  testWidgets('a coach types the team\'s own colour code', (tester) async {
    GroupFormResult? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showGroupForm(
              context,
              group: Group(id: 'g', name: 'Gold', level: 2, colour: 'gold'),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Mix your own colour'));
    await tester.tap(find.text('Mix your own colour'));
    await tester.pumpAndSettle();
    final code = find.widgetWithText(TextField, 'Or type your colour code');
    await tester.enterText(code, '#00');
    await tester.pump();
    expect(find.text('Use a code like #0047AB.'), findsOneWidget);
    await tester.enterText(code, '0047ab');
    await tester.pump();
    await tester.tap(find.text('Use this colour'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Your own colour'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(result!.colour, '#0047AB');
    expect(result!.level, 2);
  });
}
