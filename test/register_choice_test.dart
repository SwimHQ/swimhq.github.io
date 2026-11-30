import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/screens/school_screen.dart';

void main() {
  Future<String?> pick(WidgetTester tester, String label) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await askClubOrSchool(context),
            child: const Text('Register'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    expect(find.text('What are you registering?'), findsOneWidget);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('asks club or school first: club', (tester) async {
    expect(await pick(tester, 'A club'), 'club');
  });

  testWidgets('asks club or school first: school', (tester) async {
    expect(await pick(tester, 'A school'), 'school');
  });
}
