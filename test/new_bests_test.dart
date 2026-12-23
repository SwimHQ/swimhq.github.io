import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/widgets/new_bests.dart';

NewBest best({
  String? mine,
  bool isMe = false,
  String id = 'r',
  int drop = 245,
}) => NewBest.fromRow({
  'result_id': id,
  'first_name': 'Maria Isabella',
  'last_name': 'Santos-Villanueva',
  'course': 'lcm',
  'stroke': 'free',
  'distance': 1500,
  'time_cs': 115042,
  'dropped_cs': drop,
  'meet_name': 'Batang Pinoy National Championships',
  'swim_date': '2026-12-12',
  'claps': 12,
  'fires': 30,
  'my_kind': mine,
  'is_me': isMe,
});

void main() {
  test('giving, changing and taking back keeps the counts right', () {
    final clapped = best().withMine('clap');
    expect((clapped.claps, clapped.fires, clapped.mine), (13, 30, 'clap'));
    final fired = clapped.withMine('fire');
    expect((fired.claps, fired.fires, fired.mine), (12, 31, 'fire'));
    final none = fired.withMine(null);
    expect((none.claps, none.fires, none.mine), (12, 30, null));
  });

  test('the biggest time drop comes first', () {
    final list = biggestDropFirst([
      best(id: 'a', drop: 617),
      best(id: 'b', drop: 1005),
      best(id: 'c', drop: 426),
    ]);
    expect([for (final b in list) b.resultId], ['b', 'a', 'c']);
  });

  testWidgets('A long list scrolls inside the card', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: Scaffold(
          body: ListView(
            children: [
              NewBestsList(
                bests: [
                  for (var i = 0; i < 72; i++) best(id: '$i', drop: 9000 - i),
                ],
                onGive: (_, _) {},
              ),
              const Text('below the card'),
            ],
          ),
        ),
      ),
    );
    expect(find.text('below the card'), findsOneWidget);
    expect(find.textContaining('−1:30.00', findRichText: true), findsOneWidget);
    await tester.drag(find.byType(NewBestsList), const Offset(0, -9000));
    await tester.pumpAndSettle();
    expect(find.textContaining('−1:29.29', findRichText: true), findsOneWidget);
    expect(find.text('below the card'), findsOneWidget);
  });

  testWidgets('Tap gives, tap again takes back, own times do nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final given = <String?>[];
    Future<void> show(NewBest b) => tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: Scaffold(
          body: NewBestsList(bests: [b], onGive: (_, kind) => given.add(kind)),
        ),
      ),
    );
    await show(best());
    expect(tester.takeException(), isNull);
    expect(find.textContaining('−2.45', findRichText: true), findsOneWidget);
    await tester.tap(find.text('👏'));
    await show(best(mine: 'clap'));
    await tester.tap(find.text('👏'));
    await tester.tap(find.text('🔥'));
    expect(given, ['clap', null, 'fire']);
    await show(best(isMe: true));
    await tester.tap(find.text('🔥'));
    expect(given.length, 3);
    expect(find.textContaining('(you)'), findsOneWidget);
  });
}
