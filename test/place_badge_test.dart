import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/brand/brand_colors.dart';
import 'package:swimbase/export/report_doc.dart';
import 'package:swimbase/widgets/place_badge.dart';

void main() {
  testWidgets('1st is gold, 2nd silver, 3rd bronze, 4th the usual colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [
            PlaceBadge(1),
            PlaceBadge(2),
            PlaceBadge(3),
            PlaceBadge(4),
          ],
        ),
      ),
    );
    Color? circle(int place) => tester
        .widget<CircleAvatar>(
          find.ancestor(
            of: find.text('$place'),
            matching: find.byType(CircleAvatar),
          ),
        )
        .backgroundColor;
    expect(circle(1), BrandColors.gold);
    expect(circle(2), BrandColors.silver);
    expect(circle(3), BrandColors.bronze);
    expect(circle(4), isNull);
  });

  test('printed reports use the same three colours; unranked has none', () {
    for (final place in [1, 2, 3]) {
      expect(
        Color(int.parse('FF${medalFill(place)}', radix: 16)),
        BrandColors.medal(place),
      );
    }
    expect(medalFill(0), isNull);
    expect(medalFill(4), isNull);
    expect(BrandColors.medal(0), isNull);
  });
}
