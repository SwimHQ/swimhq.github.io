import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/tutorial/coach_tutorial.dart';
import 'package:swimbase/tutorial/tour.dart';
import 'package:swimbase/tutorial/tutorial_progress.dart';
import 'package:swimbase/tutorial/tutorial_screen.dart';

Membership club({bool head = true, bool groups = false, bool move = false}) =>
    Membership(
      clubId: 'c',
      clubName: 'Test Club',
      clubStatus: 'approved',
      role: head ? 'head_coach' : 'assistant_coach',
      canCreateGroups: groups,
      canMoveSwimmers: move,
    );

/// A small app with two tabs and a side menu, for a tour to walk through.
class Stage extends StatefulWidget {
  const Stage({super.key});
  @override
  State<Stage> createState() => StageState();
}

class StageState extends State<Stage> implements TourStage {
  final _page = GlobalKey<ScaffoldState>();
  final _menu = GlobalKey();
  int tab = 0;
  int saved = 0;

  @override
  void showTab(int index) => setState(() => tab = index);
  @override
  void openMenu() => _page.currentState!.openEndDrawer();
  @override
  void closeMenu() {
    final page = _page.currentState!;
    if (page.isEndDrawerOpen) page.closeEndDrawer();
  }

  @override
  Element? get menu => _menu.currentContext as Element?;

  @override
  Widget build(BuildContext context) => Scaffold(
    key: _page,
    endDrawer: Drawer(
      key: _menu,
      child: const ListTile(title: Text('Menu line')),
    ),
    body: IndexedStack(
      index: tab,
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: FilledButton(
            onPressed: () => saved++,
            child: const Text('Save'),
          ),
        ),
        ListView.builder(
          itemCount: 100,
          itemBuilder: (_, i) => ListTile(title: Text('Row $i')),
        ),
      ],
    ),
  );
}

void main() {
  // The real letters, so cards are as tall as in the app.
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/Inter-$w.ttf').readAsBytesSync();
      inter.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await inter.load();
  });

  /// Lets the tour look for its target and the pages finish moving.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<(StageState, List<bool>)> start(
    WidgetTester tester,
    List<TourStep> steps, {
    Size size = const Size(390, 800),
    double words = 1,
    bool canStop = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = words;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(theme: brandTheme(), home: const Stage()),
    );
    final stage = tester.state<StageState>(find.byType(Stage));
    final ended = <bool>[];
    runTour(
      stage: stage,
      name: 'Lesson',
      steps: steps,
      canStop: canStop,
    ).then(ended.add);
    await settle(tester);
    return (stage, ended);
  }

  final steps = [
    const TourStep(
      'One',
      'First',
      at: TourTab(0),
      target: TourTarget.label('Save'),
    ),
    const TourStep(
      'Two',
      'Second',
      at: TourTab(1),
      target: TourTarget.label('Row 80'),
    ),
    const TourStep(
      'Three',
      'Third',
      at: TourMenu(),
      target: TourTarget.label('Menu line'),
    ),
    TourStep(
      'Four',
      'Fourth',
      at: TourPage<Object?>(
        'page',
        (_) => const Scaffold(body: Center(child: Text('A page'))),
      ),
      target: const TourTarget.words('A page'),
    ),
  ];

  testWidgets('A tour opens each place, and never presses anything', (
    tester,
  ) async {
    final (stage, ended) = await start(tester, steps);
    expect(find.text('Lesson, 1 of 4'), findsOneWidget);
    // Away from the lit button nothing happens; on it, the tour goes on.
    await tester.tapAt(const Offset(300, 300));
    await settle(tester);
    expect(find.text('One'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.text('Save')));
    await settle(tester);
    expect(stage.saved, 0);

    // Scrolls down a long list to find the row.
    expect(find.text('Two'), findsOneWidget);
    expect(stage.tab, 1);
    expect(find.text('Row 80').hitTestable(), findsNothing); // dimmed
    final row = tester.getRect(find.text('Row 80'));
    final card = tester.getRect(find.byType(TourCard));
    expect(row.top, greaterThan(0));
    expect(row.bottom, lessThan(800));
    expect(card.overlaps(row), isFalse);

    await tester.tap(find.text('Next'));
    await settle(tester);
    expect(find.text('Menu line'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await settle(tester);
    expect(find.text('Menu line'), findsNothing);
    expect(find.text('A page'), findsOneWidget);

    await tester.tap(find.text('Back'));
    await settle(tester);
    expect(find.text('A page'), findsNothing);
    expect(find.text('Menu line'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await settle(tester);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(ended, [true]);
    expect(find.byType(TourCard), findsNothing);
    expect(find.text('A page'), findsNothing);
    // The app works again.
    stage.showTab(0);
    await settle(tester);
    await tester.tap(find.text('Save'));
    expect(stage.saved, 1);
  });

  testWidgets('Follows its target when the page above it grows', (
    tester,
  ) async {
    final space = ValueNotifier<double>(0);
    await start(tester, [
      TourStep(
        'Card',
        'Text',
        at: TourPage<Object?>(
          'growing',
          (_) => Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  ValueListenableBuilder<double>(
                    valueListenable: space,
                    builder: (_, h, _) => SizedBox(height: h),
                  ),
                  const Text('Late'),
                  const SizedBox(height: 2000),
                ],
              ),
            ),
          ),
        ),
        target: const TourTarget.words('Late'),
      ),
    ]);
    space.value = 1500;
    await settle(tester);
    final at = tester.getRect(find.text('Late'));
    expect(at.top, inInclusiveRange(0, 780));
    await tester.tap(find.text('Done'));
    await settle(tester);
  });

  testWidgets('X, Esc and the back button stop it', (tester) async {
    var (_, ended) = await start(tester, steps);
    await tester.tap(find.byTooltip('Stop the tour'));
    await settle(tester);
    expect(ended, [false]);

    (_, ended) = await start(tester, steps);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(ended, [false]);

    (_, ended) = await start(tester, [steps.last]);
    expect(find.text('A page'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(ended, [false]);
    expect(find.byType(TourCard), findsNothing);
  });

  testWidgets('The first tour of a new club has no way out', (tester) async {
    final (_, ended) = await start(tester, steps, canStop: false);
    expect(find.byTooltip('Stop the tour'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text('One'), findsOneWidget);
    expect(ended, isEmpty);
  });

  testWidgets('Something missing: the card still shows', (tester) async {
    final (stage, ended) = await start(tester, [
      const TourStep(
        'Gone',
        'Not there',
        at: TourTab(1),
        target: TourTarget.label('Nothing like this'),
      ),
      TourStep('Empty', 'No page', at: TourPage<Object?>('p', (_) => null)),
    ]);
    await settle(tester);
    expect(find.text('Gone'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await settle(tester);
    expect(find.text('Empty'), findsOneWidget);
    expect(stage.tab, 0);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(ended, [true]);
  });

  final everything = {
    for (final l in [
      ...coachLessons(club(), canManageDues: true),
      ...coachLessons(club(head: false), canManageDues: true),
    ])
      for (final s in l.steps) '${l.title}/${s.title}/${s.text}': s,
  };

  testWidgets('Every card fits a small phone with large words', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final s in everything.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Center(
              child: SizedBox(
                width: 296,
                child: TourCard(
                  tour: 'Invite parents and swimmers',
                  title: s.title,
                  text: s.text,
                  index: 0,
                  count: 10,
                  onBack: () {},
                  onNext: () {},
                  onStop: () {},
                  nextLabel: 'Next',
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: s.title);
      // Room is left to see what the card is about.
      expect(
        tester.getSize(find.byType(TourCard)).height,
        lessThan(568 * 0.6),
        reason: '"${s.title}" is too long',
      );
    }
  });

  test('Everything the tutorial points at still has that name', () {
    // The words on the buttons, as written in the app's own files.
    final app = StringBuffer();
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.contains('tutorial')) continue;
      app.write(f.readAsStringSync());
    }
    final all = app.toString();
    for (final s in everything.values) {
      final words = s.target?.text;
      if (words == null || words == 'otifications') continue;
      final written = words.replaceAll('\n', r'\n');
      expect(
        all,
        contains("'$written'"),
        reason:
            '"${s.title}" points at "$words", which is gone or has a '
            'new name. Change it in lib/tutorial/coach_tutorial.dart.',
      );
    }
  });

  test('A coach sees only what they are allowed to do', () {
    String text(List<Lesson> lessons) => [
      for (final l in lessons)
        for (final s in l.steps) '${l.id}: ${s.title}',
    ].join('\n');
    final head = text(coachLessons(club(), canManageDues: true));
    final assistant = text(
      coachLessons(club(head: false), canManageDues: false),
    );
    expect(head, contains('dues: '));
    expect(head, contains('Invite a coach'));
    expect(head, contains('Wrong month?'));
    expect(assistant, isNot(contains('dues: ')));
    expect(assistant, isNot(contains('Invite a coach')));
    expect(assistant, isNot(contains('Wrong month?')));
    expect(assistant, isNot(contains('Many at once')));
    expect(assistant, isNot(contains('Move swimmers')));
    expect(
      text(coachLessons(club(head: false, move: true), canManageDues: false)),
      contains('Move swimmers'),
    );
  });

  test('Finished lessons are remembered for each coach', () async {
    SharedPreferences.setMockInitialValues({});
    final a = TutorialProgress('a');
    await a.load();
    expect(a.offer, isTrue);
    await a.finish('start');
    final again = TutorialProgress('a');
    await again.load();
    expect(again.done, {'start'});
    expect(again.offer, isFalse);
    final b = TutorialProgress('b');
    await b.load();
    expect(b.offer, isTrue);
    await b.hideOffer();
    final bAgain = TutorialProgress('b');
    await bAgain.load();
    expect(bAgain.offer, isFalse);
    expect(bAgain.done, isEmpty);
  });

  for (final width in [320.0, 390.0, 1200.0]) {
    testWidgets('The list of lessons (${width.toInt()}px)', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final lessons = coachLessons(club(), canManageDues: true);
      Lesson? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await Navigator.of(context).push(
                MaterialPageRoute<Lesson>(
                  builder: (_) =>
                      TutorialScreen(lessons: lessons, done: const {'start'}),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('1 of ${lessons.length} done'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(picked!.id, lessons[1].id);
    });
  }
}
