import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/widgets/attendance_chart.dart';

void main() {
  for (final period in ['week', 'month']) {
    testWidgets('draws the $period graph and shows a tapped point', (
      tester,
    ) async {
      final periods = attendanceByPeriod(
        [
          (DateTime(2026, 1, 2), 'present'),
          (DateTime(2026, 3, 3), 'absent'),
          (DateTime(2026, 11, 24), 'late'),
        ],
        period,
        DateTime(2026, 11, 29),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AttendanceChart(periods: periods, period: period),
          ),
        ),
      );
      // The newest period with marks is picked to start with.
      expect(find.textContaining('50%'), findsOneWidget);
      // Tapping the far left picks the first week or month (January).
      await tester.tapAt(
        tester.getTopLeft(find.byType(CustomPaint).last) + const Offset(40, 50),
      );
      await tester.pump();
      expect(find.textContaining('100%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
