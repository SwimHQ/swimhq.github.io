import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/widgets/tied_places.dart';

PlaceEntry e(int place, String name) => PlaceEntry(
  place: place,
  timeCs: 3500 + place,
  title: name,
  meet: 'MEET',
  date: DateTime(2026, 1, 1),
);

void main() {
  test('ties are grouped, places stay 1, 2, 2, 3', () {
    final groups = groupTies([
      e(1, 'A'),
      e(2, 'B'),
      e(2, 'C'),
      e(3, 'D'),
    ], (x) => x.place);
    expect([for (final g in groups) g.length], [1, 2, 1]);
    expect(groups[1].map((x) => x.title), ['B', 'C']);
  });

  testWidgets('a tie shows one place and one time with both names', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: tiedPlaceTiles([e(6, 'Chloe'), e(6, 'Minerva')]),
          ),
        ),
      ),
    );
    expect(find.text('6'), findsOneWidget);
    expect(find.text('35.06'), findsOneWidget);
    expect(find.text('Chloe'), findsOneWidget);
    expect(find.text('Minerva'), findsOneWidget);
  });
}
