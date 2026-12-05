import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/widgets/delete_account_dialog.dart';

void main() {
  testWidgets('Delete my account waits until DELETE is typed', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DeleteAccountDialog())),
    );

    FilledButton button() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Delete my account'),
    );

    expect(find.textContaining('can\'t be undone'), findsOneWidget);
    expect(find.textContaining('times and attendance'), findsOneWidget);
    expect(button().onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'delet');
    await tester.pump();
    expect(button().onPressed, isNull);

    await tester.enterText(find.byType(TextField), ' delete ');
    await tester.pump();
    expect(button().onPressed, isNotNull);
  });
}
