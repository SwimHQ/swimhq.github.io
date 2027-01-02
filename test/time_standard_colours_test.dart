import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/brand/brand_colors.dart';
import 'package:swimbase/brand/brand_theme.dart';
import 'package:swimbase/time_standards.dart';
import 'package:swimbase/widgets/swimmer_bests.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'standard is green and the drop red in ${brightness.name} mode',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: brandTheme(brightness),
            home: const Scaffold(
              body: StandardMarkLine(
                mark: StandardMark(
                  standardName: 'Sample',
                  level: 'BB',
                  nextLevel: 'BBB',
                  nextTimeCs: 3436,
                  dropCs: 76,
                ),
              ),
            ),
          ),
        );

        expect(
          tester.widget<Text>(find.text('BB')).style!.color,
          BrandColors.timeStandard,
        );
        final line = tester.widget<Text>(
          find.text('Next BBB: 34.36 (drop 0.76)'),
        );
        expect(line.style!.color, BrandColors.timeStandard);
        final drop = (line.textSpan! as TextSpan).children!.single as TextSpan;
        expect(drop.text, '(drop 0.76)');
        expect(drop.style!.color, BrandColors.timeToDrop);
      },
    );
  }
}
