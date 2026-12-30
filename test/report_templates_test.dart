import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/attendance_report.dart';
import 'package:swimbase/export/report_doc.dart';
import 'package:swimbase/export/word_template.dart';
import 'package:swimbase/meet_report.dart';
import 'package:swimbase/report_templates.dart';
import 'package:swimbase/screens/report_templates_screen.dart';
import 'package:swimbase/widgets/own_template_button.dart';
import 'package:xml/xml.dart';

import 'support/pretend_supabase.dart';

// A club's own Word templates for its reports.

/// Made in Word's own format, with {{month}} and {{swimmer}} cut into
/// pieces as Word does.
final _word = File('test/support/word_template.docx').readAsBytesSync();

String _part(Uint8List docx, String name) =>
    utf8.decode(ZipDecoder().decodeBytes(docx).findFile(name)!.readBytes()!);

/// Every line of text in the file, in order.
List<String> _lines(Uint8List docx, [String part = 'word/document.xml']) => [
  for (final p in XmlDocument.parse(
    _part(docx, part),
  ).descendantElements.where((e) => e.name.qualified == 'w:p'))
    p.descendantElements
        .where((e) => e.name.qualified == 'w:t')
        .map((t) => t.innerText)
        .join(),
].where((l) => l.isNotEmpty).toList();

ReportMark _mark(String who, int month, int day, String status) => ReportMark(
  swimmerId: who,
  firstName: who,
  lastName: 'Test & Co',
  date: DateTime(2026, month, day),
  status: status,
  venue: 'Pool A',
  sessionId: '$month-$day',
);

AttendanceReport _attendance() => AttendanceReport(
  teamName: 'Blue Fins',
  from: DateTime(2026, 8),
  to: DateTime(2026, 9),
  marks: [
    for (var d = 1; d <= 6; d++) ...[
      _mark('Ana', 8, d, 'present'),
      _mark('Bea', 8, d, d == 1 ? 'absent' : 'late'),
    ],
    _mark('Ana', 9, 1, 'present'),
  ],
);

ReportSwim _swim(
  String who,
  String gender,
  int distance,
  int cs, {
  int? seed,
  int? place,
  String? division,
  bool dq = false,
}) => ReportSwim(
  swimmerId: who,
  firstName: who,
  lastName: 'Test',
  gender: gender,
  course: 'lcm',
  stroke: 'free',
  distance: distance,
  timeCs: cs,
  seedCs: seed,
  place: place,
  division: division,
  dq: dq,
);

MeetReport _meet(List<ReportSwim> swims) => MeetReport(
  teamName: 'Blue Fins',
  meetName: 'Winter Cup',
  start: DateTime(2026, 12, 5),
  swims: swims,
);

Uint8List _simple(List<ReportBlock> blocks, {String header = ''}) =>
    reportToDocx(ReportDoc(title: 't', headerLines: [header], blocks: blocks));

ReportTable _row(List<String> cells) => ReportTable(
  header: [for (final _ in cells) const ReportCell('H')],
  rows: [
    [for (final c in cells) ReportCell(c)],
  ],
  widths: [for (final _ in cells) 1],
);

void _expectProblem(TemplateKind kind, Uint8List docx, String part) => expect(
  () => WordTemplate(docx).check(kind.spots),
  throwsA(
    isA<TemplateException>().having(
      (e) => e.message,
      'message',
      contains(part),
    ),
  ),
);

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  final today = DateTime(2026, 12, 31);

  test('a Word file is filled in, a page for each month and Overall', () {
    WordTemplate(_word).check(TemplateKind.attendance.spots);
    final made = fillAttendanceTemplate(_word, _attendance(), today);
    expect(_lines(made), [
      'Attendance: August 2026 for all',
      '6 sessions, 2 swimmers',
      ...['No.', 'Name', 'Attendance'],
      ...['1', 'Test & Co, Ana', '6/6 (100%)'],
      ...['2', 'Test & Co, Bea', '5/6 (83%)'],
      'Signed by the head coach',
      'Attendance: September 2026 for all',
      '1 sessions, 1 swimmers',
      ...['No.', 'Name', 'Attendance'],
      ...['-', 'Test & Co, Ana', '1/1 (100%)'],
      'Signed by the head coach',
      'Attendance: Overall: August - September 2026 for all',
      '7 sessions, 2 swimmers',
      ...['No.', 'Name', 'Attendance'],
      ...['1', 'Test & Co, Ana', '7/7 (100%)'],
      ...['2', 'Test & Co, Bea', '5/6 (83%)'],
      'Signed by the head coach',
    ]);
    final document = _part(made, 'word/document.xml');
    expect('w:type="page"'.allMatches(document).length, 2);
    expect('<w:sectPr'.allMatches(document).length, 1);
    expect(_lines(made, 'word/header1.xml'), [
      'Blue Fins · August - September 2026',
    ]);
    expect(_lines(made, 'word/footer1.xml'), ['Made 31 Dec 2026']);
    // Everything else in the file is still there.
    List<String> names(Uint8List f) => [
      for (final x in ZipDecoder().decodeBytes(f)) x.name,
    ];
    expect(names(made), names(_word));
  });

  test('meet lists: side by side, classes, no medals', () {
    final docx = _simple([
      _row(['{{boys improved name}}', '{{girls improved name}}']),
      _row(['{{girls medal class}}', '{{girls medal name}}', '{{girls gold}}']),
      _row(['{{boys medal name}}']),
      _row(['{{number}}', '{{swimmer}}', '{{finals time}}', '{{place}}']),
    ]);
    WordTemplate(docx).check(TemplateKind.meet.spots);
    final made = fillMeetTemplate(
      docx,
      _meet([
        _swim('Ana', 'female', 50, 3000, seed: 3100, place: 1, division: 'B'),
        _swim('Ana', 'female', 100, 0, dq: true),
        _swim('Bea', 'female', 50, 2900, seed: 3100, place: 1, division: 'A'),
        _swim('Dan', 'male', 50, 2800, seed: 2900),
      ]),
      today,
    );
    expect(_lines(made), [
      ...['H', 'H', 'Dan Test', 'Bea Test', 'Ana Test'],
      ...['H', 'H', 'H', 'A', 'Bea Test', '1', 'B', 'Ana Test', '1'],
      'H',
      ...['H', 'H', 'H', 'H'],
      ...['1', 'Ana Test', '30.00', '1B', 'DQ', 'DQ'],
      ...['2', 'Bea Test', '29.00', '1A', '3', 'Dan Test', '28.00'],
    ]);
  });

  test('a table with nothing left in it goes', () {
    final template = _simple([
      ReportText('{{meet name}}'),
      ReportTable(
        header: const [ReportCell('{{boys medal name}}')],
        rows: const [],
        widths: const [1],
      ),
    ]);
    final made = fillMeetTemplate(template, _meet([]), today);
    expect(_part(made, 'word/document.xml'), isNot(contains('<w:tbl>')));
  });

  test('the examples can be uploaded as they are', () {
    for (final kind in TemplateKind.values) {
      WordTemplate(exampleTemplate(kind)).check(kind.spots);
    }
    final swims = [_swim('Ana', 'female', 50, 3000, seed: 3100, place: 1)];
    for (final made in [
      fillMeetTemplate(exampleTemplate(TemplateKind.meet), _meet(swims), today),
      fillAttendanceTemplate(
        exampleTemplate(TemplateKind.attendance),
        _attendance(),
        today,
      ),
    ]) {
      expect(_part(made, 'word/document.xml'), isNot(contains('{{')));
      expect(_part(made, 'word/header1.xml'), contains('Blue Fins'));
    }
  });

  test('what is wrong with a template is said', () {
    const kind = TemplateKind.attendance;
    _expectProblem(kind, Uint8List.fromList([1, 2, 3]), 'ends in .docx');
    _expectProblem(
      kind,
      _simple([ReportText('{{swimer}}')]),
      'doesn\'t know {{swimer}}',
    );
    _expectProblem(
      kind,
      _simple([ReportText('{{swimmer}}')]),
      'inside a table row',
    );
    _expectProblem(
      kind,
      _simple([ReportText('Hi')], header: '{{month}}'),
      'header or footer',
    );
    _expectProblem(
      kind,
      _simple([ReportText('Hi {{club name}')]),
      'missing in "Hi {{club name}"',
    );
    _expectProblem(kind, _simple([ReportText('Hi')]), 'nothing to fill in');
  });

  Future<void> open(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(320, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: brandTheme(), home: home));
    await settle(tester);
  }

  testWidgets('the head coach uploads a template', (tester) async {
    functions['save_report_template'] = null;
    tables['club_report_templates'] = [];
    var file = _simple([ReportText('{{swimer}}')]);
    pickTemplate = () async => (name: 'Ours.docx', bytes: file);
    await open(
      tester,
      const ReportTemplatesScreen(clubId: 'club', canEdit: true),
    );
    await tester.tap(find.text('Upload Word file').first);
    await settle(tester);
    expect(find.textContaining('doesn\'t know {{swimer}}'), findsOneWidget);
    expect(called, isEmpty);

    file = _word;
    tables['club_report_templates'] = [
      {
        'kind': 'attendance',
        'file_name': 'Ours.docx',
        'updated_at': '2026-12-31T04:00:00Z',
      },
    ];
    await tester.tap(find.text('Upload Word file').first);
    await settle(tester);
    expect(sent['save_report_template'], {
      'p_club_id': 'club',
      'p_kind': 'attendance',
      'p_file_name': 'Ours.docx',
      'p_content': base64Encode(_word),
    });
    expect(find.textContaining('Ours.docx, uploaded'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove').last);
    await settle(tester);
    expect(sent['save_report_template']!['p_content'], isNull);
  });

  testWidgets('other coaches only look', (tester) async {
    tables['club_report_templates'] = [];
    await open(
      tester,
      const ReportTemplatesScreen(clubId: 'club', canEdit: false),
    );
    expect(find.text('Upload Word file'), findsNothing);
    expect(find.text('Get an example'), findsNWidgets(2));
    await tester.tap(find.text('Spots you can use').first);
    await tester.pumpAndSettle();
    expect(find.text('{{club name}}'), findsOneWidget);
  });

  testWidgets('the report offers it only when there is one', (tester) async {
    tables['club_report_templates'] = [
      {
        'kind': 'meet',
        'file_name': 'Ours.docx',
        'updated_at': '2026-12-31T04:00:00Z',
      },
    ];
    Widget button(TemplateKind kind) => OwnTemplateButton(
      clubId: 'club',
      kind: kind,
      fileName: 'x.docx',
      fill: (t) => t,
    );
    await open(tester, Scaffold(body: button(TemplateKind.attendance)));
    expect(find.text('Our own template (Word)'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await open(tester, Scaffold(body: button(TemplateKind.meet)));
    expect(find.text('Our own template (Word)'), findsOneWidget);
  });
}
