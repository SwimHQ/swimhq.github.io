import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/roster.dart';
import 'package:swimbase/screens/swimmer_form.dart';

Swimmer _s([String? nickname]) => Swimmer.fromRow({
  'id': 's1',
  'first_name': 'Ramon',
  'last_name': 'Silang',
  'birth_date': '2012-03-04',
  'gender': 'male',
  'nickname': nickname,
});

/// Opens the form, runs [act] on it and gives back what was saved.
Future<SwimmerFormResult?> _form(
  WidgetTester tester,
  Swimmer swimmer,
  Future<void> Function() act, {
  bool coach = true,
}) async {
  SwimmerFormResult? result;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showSwimmerForm(
            context,
            swimmer: swimmer,
            canChangeGender: coach,
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await act();
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  final box = find.widgetWithText(TextField, 'Nickname (optional)');

  test('the nickname shows in lists and titles, not in the real name', () {
    final s = _s(' Monch ');
    expect(s.listName, 'Silang, Ramon "Monch"');
    expect(s.displayName, 'Ramon "Monch" Silang');
    expect(s.fullName, 'Ramon Silang');
    expect(s.realListName, 'Silang, Ramon');
  });

  test('without a nickname nothing changes', () {
    for (final s in [_s(), _s('  ')]) {
      expect(s.nickname, isNull);
      expect(s.listName, 'Silang, Ramon');
      expect(s.displayName, 'Ramon Silang');
    }
  });

  test('search finds a swimmer by nickname', () {
    expect(nameMatchesSearch('monch', 'Ramon', 'Silang', 'Monch'), isTrue);
    expect(nameMatchesSearch('monch', 'Ramon', 'Silang'), isFalse);
    expect(_s('Monch').searchName, 'Ramon Silang Monch');
  });

  test('the printed roster keeps the real name', () {
    final html = rosterHtml('Test Club', buildRoster([], [_s('Monch')]));
    expect(html, contains('Silang, Ramon'));
    expect(html, isNot(contains('Monch')));
  });

  testWidgets('a coach sets a nickname', (tester) async {
    final r = await _form(
      tester,
      _s(),
      () => tester.enterText(box, '  Mon   Mon '),
    );
    expect(r!.nickname, 'Mon Mon');
  });

  testWidgets('a coach removes a nickname', (tester) async {
    final r = await _form(tester, _s('Monch'), () async {
      expect(find.text('Monch'), findsOneWidget);
      await tester.enterText(box, '');
    });
    expect(r!.nickname, isNull);
  });

  testWidgets('parents don\'t get the nickname box', (tester) async {
    await _form(tester, _s('Monch'), () async {
      expect(box, findsNothing);
    }, coach: false);
  });
}
