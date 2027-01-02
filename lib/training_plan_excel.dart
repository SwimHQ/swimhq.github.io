/// The training plan as an Excel sheet: the template coaches fill in, and
/// reading it back. One row for each group on each day, so any plan fits.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'export/export.dart' show htmlEscape;
import 'export/zip.dart';
import 'logic.dart';
import 'training_plan.dart';

const xlsxMimeType =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// Kinds of training to pick from. Coaches can write their own too.
const planFocuses = [
  'Technique',
  'Easy',
  'Aerobic',
  'Threshold',
  'IM',
  'VO2',
  'Race pace',
  'Speed',
  'Power',
  'Test',
  'Meet',
  'No training',
];

// ---------- Making the template ------------------------------------------

/// The number Excel keeps for a day.
int _serial(DateTime d) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(DateTime.utc(1899, 12, 30)).inDays;

// The looks in styles.xml, by their place there.
const _plain = 0, _head = 1, _date = 2, _text = 3, _metres = 4;
// The same three with a light colour, for every second week.
const _tinted = 3;
const _bold = 8;

String _cell(String column, int row, Object? value, int style) {
  final at = 'r="$column$row" s="$style"';
  return switch (value) {
    null => '<c $at/>',
    final int n => '<c $at><v>$n</v></c>',
    _ =>
      '<c $at t="inlineStr"><is><t xml:space="preserve">'
          '${htmlEscape('$value')}</t></is></c>',
  };
}

String _sheet({
  required List<double> widths,
  required List<String> rows,
  bool table = true,
  String after = '',
}) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<sheetViews><sheetView workbookViewId="0">'
    '${table ? '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>' : ''}'
    '</sheetView></sheetViews>'
    '<cols>${[for (final (i, w) in widths.indexed) '<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"/>'].join()}</cols>'
    '<sheetData>${rows.join()}</sheetData>$after</worksheet>';

/// An empty plan from [first] to [last] as an Excel file: a row for each of
/// the [groups] on every day but Sunday, with the date and the group filled
/// in already.
Uint8List buildPlanTemplate({
  required List<String> groups,
  required DateTime first,
  required DateTime last,
}) {
  final plan = [
    '<row r="1" ht="22" customHeight="1">'
        '${[
          for (final (i, h) in const ['Date', 'Group', 'Training', 'Metres', 'Goal', 'Optional', 'Easy week'].indexed) _cell('ABCDEFG'[i], 1, h, _head),
        ].join()}'
        '</row>',
  ];
  final weeks = [
    '<row r="1" ht="22" customHeight="1">${_cell('A', 1, 'Week of', _head)}'
        '${_cell('B', 1, 'Note', _head)}</row>',
  ];
  final start = weekStart(first);
  var week = 0;
  for (
    var monday = start;
    !monday.isAfter(last);
    monday = DateTime(monday.year, monday.month, monday.day + 7)
  ) {
    final tint = week.isOdd ? _tinted : 0;
    week++;
    final w = weeks.length + 1;
    weeks.add(
      '<row r="$w">${_cell('A', w, _serial(monday), _date + tint)}'
      '${_cell('B', w, null, _text + tint)}</row>',
    );
    for (var i = 0; i < 6; i++) {
      final day = DateTime(monday.year, monday.month, monday.day + i);
      if (day.isBefore(first) || day.isAfter(last)) continue;
      for (final g in groups) {
        final r = plan.length + 1;
        plan.add(
          '<row r="$r">${_cell('A', r, _serial(day), _date + tint)}'
          '${_cell('B', r, g, _text + tint)}'
          '${_cell('C', r, null, _text + tint)}'
          '${_cell('D', r, null, _metres + tint)}'
          '${_cell('E', r, null, _text + tint)}'
          '${_cell('F', r, null, _text + tint)}'
          '${_cell('G', r, null, _text + tint)}</row>',
        );
      }
    }
  }
  // A few spare rows, for a Sunday or a second look at the list.
  final end = plan.length + 500;
  String list(String column, String from, String title, String prompt) =>
      '<dataValidation type="list" allowBlank="1" showInputMessage="1" '
      'promptTitle="$title" prompt="${htmlEscape(prompt)}" '
      'sqref="${column}2:$column$end"><formula1>$from</formula1>'
      '</dataValidation>';
  final checks =
      '<autoFilter ref="A1:G${plan.length}"/>'
      '<dataValidations count="5">'
      '${list('B', 'Lists!\$A\$1:\$A\$${groups.length}', 'Group', 'Pick one of your groups.')}'
      '${list('C', 'Lists!\$B\$1:\$B\$${planFocuses.length}', 'Training', 'Pick one, or write your own.')}'
      '<dataValidation allowBlank="1" showInputMessage="1" promptTitle="Metres" '
      'prompt="For the whole day. For example 3200, or 1000-1300. Leave it empty for a meet." '
      'sqref="D2:D$end"/>'
      '${list('F', '"Yes"', 'Optional', 'Yes when the metres can be left out. They are not counted in the week.')}'
      '${list('G', '"Yes"', 'Easy week', 'Yes on one day makes it an easy week for that group.')}'
      '</dataValidations>';

  final help = [
    ('How to fill in your training plan', _bold),
    ('', _plain),
    (
      'On the sheet "Plan", every row is one group on one day. Fill in the training, the metres and the goal.',
      _text,
    ),
    ('Leave a row empty when nothing is planned.', _text),
    (
      'You can copy and paste, delete rows, or add rows at the bottom, for example for a Sunday.',
      _text,
    ),
    ('Keep the headings in the first row as they are.', _text),
    (
      'On the sheet "Week notes" you can write a note for a whole week, such as a meet.',
      _text,
    ),
    (
      'When you are done, open Training plan in SwimHQ, tap Upload a plan, and choose this file. In Google Sheets, first use File, Download, Microsoft Excel.',
      _text,
    ),
    ('You can check everything before it is saved.', _text),
    ('', _plain),
    ('An example', _bold),
    ('Training: Technique', _text),
    ('Metres: 3200', _text),
    (
      'Goal: Same number of strokes on every length, with long glides off the wall.',
      _text,
    ),
  ];
  const ns = 'http://schemas.openxmlformats.org';
  const sheets = ['Plan', 'Week notes', 'How to fill in', 'Lists'];
  const fonts = '<name val="Arial"/><family val="2"/>';
  String xf(int font, int fill, int format, {bool border = true}) =>
      '<xf numFmtId="$format" fontId="$font" fillId="$fill" '
      'borderId="${border ? 1 : 0}" xfId="0" applyNumberFormat="1" '
      'applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
      '<alignment vertical="top" wrapText="1"'
      '${format == 3
          ? ' horizontal="right"'
          : format == 164
          ? ' horizontal="left"'
          : ''}/></xf>';
  return makeZip({
    '[Content_Types].xml':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="$ns/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$xlsxMimeType.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '${[for (var i = 1; i <= sheets.length; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}'
        '</Types>',
    '_rels/.rels':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="$ns/package/2006/relationships">'
        '<Relationship Id="rId1" Type="$ns/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="$ns/spreadsheetml/2006/main" xmlns:r="$ns/officeDocument/2006/relationships">'
        '<sheets>${[for (final (i, s) in sheets.indexed) '<sheet name="$s" sheetId="${i + 1}"${s == 'Lists' ? ' state="hidden"' : ''} r:id="rId${i + 1}"/>'].join()}</sheets>'
        // Excel needs this name for the filter arrows.
        '<definedNames><definedName name="_xlnm._FilterDatabase" localSheetId="0" hidden="1">Plan!\$A\$1:\$G\$${plan.length}</definedName></definedNames>'
        '</workbook>',
    'xl/_rels/workbook.xml.rels':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="$ns/package/2006/relationships">'
        '${[for (var i = 1; i <= sheets.length; i++) '<Relationship Id="rId$i" Type="$ns/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
        '<Relationship Id="rId${sheets.length + 1}" Type="$ns/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/styles.xml':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="$ns/spreadsheetml/2006/main">'
        '<numFmts count="1"><numFmt numFmtId="164" formatCode="ddd\\ mmm\\ d\\,\\ yyyy"/></numFmts>'
        '<fonts count="3"><font><sz val="11"/>$fonts</font>'
        '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/>$fonts</font>'
        '<font><b/><sz val="13"/>$fonts</font></fonts>'
        '<fills count="4"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF0B1220"/><bgColor indexed="64"/></patternFill></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FFEEF4FF"/><bgColor indexed="64"/></patternFill></fill></fills>'
        '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>'
        '<border>${[
          for (final side in const ['left', 'right', 'top', 'bottom']) '<$side style="thin"><color rgb="FFD5DBE5"/></$side>',
        ].join()}<diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="9"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '${xf(1, 2, 0)}'
        '${xf(0, 0, 164)}${xf(0, 0, 0)}${xf(0, 0, 3)}'
        '${xf(0, 3, 164)}${xf(0, 3, 0)}${xf(0, 3, 3)}'
        '${xf(2, 0, 0, border: false)}</cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
        '</styleSheet>',
    'xl/worksheets/sheet1.xml': _sheet(
      widths: const [19, 26, 18, 14, 70, 11, 12],
      rows: plan,
      after: checks,
    ),
    'xl/worksheets/sheet2.xml': _sheet(widths: const [19, 70], rows: weeks),
    'xl/worksheets/sheet3.xml': _sheet(
      widths: const [90],
      table: false,
      rows: [
        for (final (i, (words, style)) in help.indexed)
          '<row r="${i + 1}">${_cell('A', i + 1, words.isEmpty ? null : words, style)}</row>',
      ],
    ),
    'xl/worksheets/sheet4.xml': _sheet(
      widths: const [30, 20],
      table: false,
      rows: [
        for (var i = 0; i < groups.length || i < planFocuses.length; i++)
          '<row r="${i + 1}">'
              '${i < groups.length ? _cell('A', i + 1, groups[i], _plain) : ''}'
              '${i < planFocuses.length ? _cell('B', i + 1, planFocuses[i], _plain) : ''}'
              '</row>',
      ],
    ),
  });
}

// ---------- Reading it back ----------------------------------------------

/// The cells of one sheet by row number, then by column (A is 0). A value is
/// a [num], or text without spaces around it.
typedef _Grid = Map<int, Map<int, Object>>;

class _Workbook {
  _Workbook(Uint8List bytes) {
    final files = {
      for (final f in ZipDecoder().decodeBytes(bytes))
        if (f.isFile) f.name: f,
    };
    XmlDocument? read(String path) {
      final f = files[path];
      return f == null ? null : XmlDocument.parse(utf8.decode(f.readBytes()!));
    }

    final book = read('xl/workbook.xml');
    if (book == null) throw const FormatException('Not an Excel file');
    final from1904 = _all(
      book,
      'workbookPr',
    ).any((p) => const ['1', 'true'].contains(p.getAttribute('date1904')));
    _dayZero = from1904 ? DateTime.utc(1904) : DateTime.utc(1899, 12, 30);
    final targets = {
      for (final r in _all(read('xl/_rels/workbook.xml.rels')!, 'Relationship'))
        r.getAttribute('Id'): r.getAttribute('Target')!,
    };
    final shared = switch (read('xl/sharedStrings.xml')) {
      null => const <String>[],
      final x => [for (final si in _all(x, 'si')) _words(si)],
    };
    for (final s in _all(book, 'sheet')) {
      final id = s.attributes
          .where((a) => a.name.local == 'id')
          .firstOrNull
          ?.value;
      final target = targets[id];
      if (target == null) continue;
      final x = read(
        target.startsWith('/') ? target.substring(1) : 'xl/$target',
      );
      if (x != null) sheets.add(_grid(x, shared));
    }
  }

  late final DateTime _dayZero;
  final sheets = <_Grid>[];

  static Iterable<XmlElement> _all(XmlNode x, String name) =>
      x.descendants.whereType<XmlElement>().where((e) => e.name.local == name);

  /// Leaves out the small reading aids (rPh) of Japanese and Chinese.
  static String _words(XmlElement e) => [
    for (final t in _all(e, 't'))
      if ((t.parent as XmlElement?)?.name.local != 'rPh') t.innerText,
  ].join();

  static _Grid _grid(XmlDocument x, List<String> shared) {
    final grid = <int, Map<int, Object>>{};
    var row = 0;
    for (final r in _all(x, 'row')) {
      row = int.tryParse(r.getAttribute('r') ?? '') ?? row + 1;
      final cells = grid[row] = {};
      var column = -1;
      for (final c in r.childElements.where((e) => e.name.local == 'c')) {
        final letters = RegExp('^[A-Z]+')
            .stringMatch(c.getAttribute('r') ?? '');
        column = letters == null
            ? column + 1
            : letters.codeUnits.fold(0, (n, u) => n * 26 + u - 64) - 1;
        final v = _all(c, 'v').firstOrNull?.innerText;
        final type = c.getAttribute('t');
        final Object? value = switch (type) {
          's' => shared.elementAtOrNull(int.tryParse(v ?? '') ?? -1),
          'inlineStr' => _words(c),
          null || 'n' => num.tryParse(v ?? ''),
          'b' => v == '1' ? 'Yes' : '',
          _ => v,
        };
        if (value is String) {
          final tidy = value.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (tidy.isNotEmpty) cells[column] = tidy;
        } else if (value != null) {
          cells[column] = value;
        }
      }
    }
    return grid;
  }

  /// The day in a cell, whether Excel knows it is one or it is only text.
  /// Null when it isn't clear, such as 1/2/2027.
  DateTime? day(Object? value) {
    DateTime? real(int y, int m, int d) {
      final day = DateTime(y, m, d);
      return y >= 2000 && y < 2100 && day.month == m && day.day == d
          ? day
          : null;
    }

    if (value is num) {
      if (value < 30000 || value > 80000) return null;
      final d = _dayZero.add(Duration(days: value.floor()));
      return real(d.year, d.month, d.day);
    }
    if (value is! String) return null;
    final iso = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(value);
    if (iso != null) {
      return real(int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!));
    }
    final slash = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$')
        .firstMatch(value);
    if (slash != null) {
      final a = int.parse(slash[1]!), b = int.parse(slash[2]!);
      final y = int.parse(slash[3]!);
      if (a > 12) return real(y, b, a);
      return b > 12 || a == b ? real(y, a, b) : null;
    }
    // "Mon Jan 4, 2027", "4 January 2027".
    final year = RegExp(r'\b(20\d\d)\b').firstMatch(value)?[1];
    final number = RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)?\b')
        .firstMatch(value)?[1];
    final month = RegExp('[A-Za-z]{3,}')
        .allMatches(value)
        .map((m) => monthNumber(m[0]!))
        .nonNulls
        .firstOrNull;
    if (year == null || number == null || month == null) return null;
    return real(int.parse(year), month, int.parse(number));
  }
}

/// Reads a filled-in template. The columns can be in any order and on any
/// sheet, under the headings Date, Group and Training. Null when there is no
/// such sheet, a plan without groups when nothing is filled in, and a
/// [FormatException] or another error when it isn't an Excel file.
ParsedPlan? parsePlanExcel(Uint8List bytes) {
  final book = _Workbook(bytes);
  final problems = <String>[];
  final groups = <String, ParsedPlanGroup>{};
  final notes = <DateTime, String>{};
  final easy = <(String, DateTime)>{};
  var found = false;

  for (final grid in book.sheets) {
    // The headings, in one of the first rows.
    ({int row, Map<String, int> at})? head;
    for (final MapEntry(key: row, value: cells) in grid.entries.take(20)) {
      final at = <String, int>{};
      for (final MapEntry(key: column, :value) in cells.entries) {
        at.putIfAbsent('$value'.toLowerCase(), () => column);
      }
      if (at.containsKey('date') &&
              at.containsKey('group') &&
              at.containsKey('training') ||
          at.containsKey('week of') && at.containsKey('note')) {
        head = (row: row, at: at);
        break;
      }
    }
    if (head == null) continue;
    final at = head.at;
    final rows = grid.entries.where((e) => e.key > head!.row);

    if (!at.containsKey('training')) {
      for (final MapEntry(key: row, value: cells) in rows) {
        final note = cells[at['note']]?.toString();
        if (note == null) continue;
        final day = book.day(cells[at['week of']]);
        if (day == null) {
          problems.add('Week notes, row $row: the date can\'t be read.');
          continue;
        }
        notes[weekStart(day)] = _short(note, 300);
      }
      continue;
    }

    found = true;
    for (final MapEntry(key: row, value: cells) in rows) {
      String text(String column) => cells[at[column]]?.toString() ?? '';
      bool yes(String column) => const [
        'yes',
        'y',
        'x',
        'true',
        '1',
        '✓',
      ].contains(text(column).toLowerCase());
      final focus = text('training'), goal = text('goal');
      final name = text('group');
      if (focus.isEmpty && goal.isEmpty && text('metres').isEmpty) {
        // Nothing planned, but it can still say that the week is easy.
        final day = book.day(cells[at['date']]);
        if (yes('easy week') && day != null) {
          easy.add((name.toLowerCase(), weekStart(day)));
        }
        continue;
      }
      void leftOut(String why) => problems.add('Row $row was left out: $why');
      final day = book.day(cells[at['date']]);
      if (day == null) {
        leftOut(
          cells[at['date']] == null
              ? 'it has no date.'
              : 'its date can\'t be read. Write it like 2027-01-25.',
        );
        continue;
      }
      if (name.isEmpty) {
        leftOut('it has no group.');
        continue;
      }
      if (focus.isEmpty) {
        leftOut('write the type of training, for example Technique.');
        continue;
      }
      final group = groups.putIfAbsent(
        name.toLowerCase(),
        () => ParsedPlanGroup(name, null),
      );
      if (group.days.any((d) => d.day == day)) {
        leftOut('$name already has ${formatDayShort(day)} in a row above.');
        continue;
      }
      final written = cells[at['metres']];
      final metres = switch (written) {
        null => null,
        // Sums can end a hair off a whole number.
        final num n when (n - n.round()).abs() > 0.001 || n < 0 => null,
        final num n => parseMetres('${n.round()}'),
        _ => parseMetres('$written'.replaceAll('\u2013', '-')),
      };
      if (written != null && metres == null) {
        problems.add(
          'Row $row: the metres "$written" can\'t be read, so this day has '
          'none. Write them like 3200 or 1000-1300.',
        );
      }
      if (yes('easy week')) easy.add((name.toLowerCase(), weekStart(day)));
      if (focus.length > 60 || goal.length > 500) {
        problems.add('Row $row is too long, so its end was cut off.');
      }
      group.days.add(
        PlanDay(
          day: day,
          focus: _short(focus, 60),
          from: metres?.from,
          to: metres?.to,
          optional: metres != null && yes('optional'),
          goal: _short(goal, 500),
        ),
      );
    }
  }
  if (!found) return null;

  for (final MapEntry(key: name, value: group) in groups.entries) {
    final days = [
      for (final d in group.days)
        easy.contains((name, weekStart(d.day)))
            ? PlanDay(
                day: d.day,
                focus: d.focus,
                from: d.from,
                to: d.to,
                optional: d.optional,
                goal: d.goal,
                easyWeek: true,
              )
            : d,
    ]..sort((a, b) => a.day.compareTo(b.day));
    group.days
      ..clear()
      ..addAll(days);
  }
  final used = [
    for (final g in groups.values)
      if (g.days.isNotEmpty) g,
  ];
  final days = [for (final g in used) ...g.days]
    ..sort((a, b) => a.day.compareTo(b.day));
  bool closed(PlanDay d) => d.focus.toLowerCase() == 'no training';
  final open = {
    for (final d in days)
      if (!closed(d)) d.day,
  };
  return ParsedPlan(
    groups: used,
    weekNotes: days.isEmpty
        ? const {}
        : {
            // Only for weeks that are in the plan.
            for (final e in notes.entries)
              if (!e.key.isBefore(weekStart(days.first.day)) &&
                  !e.key.isAfter(days.last.day))
                e.key: e.value,
          },
    weeks: days.isEmpty ? 0 : weekNumber(days.first.day, days.last.day),
    noTraining: {
      for (final d in days)
        if (closed(d) && !open.contains(d.day)) d.day,
    }.toList(),
    problems: problems,
  );
}

String _short(String s, int most) => s.length > most ? s.substring(0, most) : s;
