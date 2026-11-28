import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/screens/delete_swimmer_dialog.dart';

void main() {
  /// Opens the dialog; the returned function gives the coach's answer.
  Future<bool? Function()> open(WidgetTester tester) async {
    bool? got;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => got = await confirmDeleteSwimmer(
              context,
              firstName: 'Ana',
              fullName: 'Ana Cruz',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => got;
  }

  FilledButton deleteButton(WidgetTester tester) => tester.widget<FilledButton>(
    find.widgetWithText(FilledButton, 'Delete'),
  );

  testWidgets('Delete only works after typing the first name', (tester) async {
    final result = await open(tester);

    expect(find.text('Delete Ana Cruz?'), findsOneWidget);
    expect(deleteButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'An');
    await tester.pump();
    expect(deleteButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), ' ana ');
    await tester.pump();
    expect(deleteButton(tester).onPressed, isNotNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(result(), isTrue);
  });

  testWidgets('Cancel does not delete', (tester) async {
    final result = await open(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result(), isFalse);
  });
}
