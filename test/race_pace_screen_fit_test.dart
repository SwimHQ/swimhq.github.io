import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/race_pace_screen.dart';

SwimResult sw(String st, int d, int cs) => SwimResult(
  id: '$st$d',
  swimmerId: 's',
  course: 'lcm',
  stroke: st,
  distance: d,
  timeCs: cs,
  meetName: 'M',
  date: DateTime(2026, 11, 1),
);

void main() {
  for (final width in [1500.0, 1100.0, 400.0]) {
    testWidgets('opens on Goals, and zones lay out at $width wide', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final results = [
        for (final s in ['free', 'back', 'breast', 'fly', 'im'])
          for (final d in [50, 100, 200, 400]) sw(s, d, d * 70),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: RacePaceScreen(
            swimmer: Swimmer.fromRow(const {
              'id': 's',
              'first_name': 'A',
              'last_name': 'B',
              'birth_date': '2012-01-01',
            }),
            results: results,
            course: 'lcm',
          ),
        ),
      );
      await tester.pump();
      // It opens on Goals; the zones are one tap away.
      expect(find.text('Splits by 25s'), findsOneWidget);
      expect(find.text('Training zones'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Race pace'));
      await tester.pump();
      expect(find.text('Training zones'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.text('Butterfly'), findsOneWidget);
    });
  }
}
