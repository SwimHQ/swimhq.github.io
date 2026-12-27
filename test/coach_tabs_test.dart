import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/screens/club_screen.dart';

void main() {
  setUpAll(() async {
    // The app's real font: the test font is about twice as wide.
    final inter = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/Inter-$weight.ttf').readAsBytesSync();
      inter.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await inter.load();
  });

  for (final width in [320.0, 360.0, 390.0, 412.0, 1200.0]) {
    testWidgets('Coach tabs fit on a ${width.toInt()}px wide phone', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.5,
            child: child!,
          ),
          home: Scaffold(
            bottomNavigationBar: CoachTabBar(
              selectedIndex: 4, // bold is the widest
              onSelected: (_) {},
            ),
          ),
        ),
      );

      // No "overflowed" errors while laying out the tabs.
      expect(tester.takeException(), isNull);
      for (final label in [
        'Team\nDashboard',
        'Training\nGroups',
        'Team\nCalendar',
        'Meet\nResults',
        'Club\nManagement',
      ]) {
        expect(find.text(label), findsOneWidget);
        // Two lines each: no word is broken in the middle.
        expect(
          tester.getSize(find.text(label)).height,
          tester.getSize(find.text('Meet\nResults')).height,
          reason: label,
        );
      }
    });
  }
}
