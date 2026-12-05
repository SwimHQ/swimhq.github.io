/// Reads a monthly attendance sheet PDF (the kind printed from a Google
/// Sheet): one row per swimmer, one column per day of the month, with a
/// mark such as P or L/E in the box when the swimmer trained.
///
/// The text pieces and their places come from web/pdf_text.js
/// (swimbasePickPdfWords). Pure Dart so it can be tested without a browser.
library;

import 'dart:convert';

import 'hytek.dart' show NamedSwimmer, matchName;

/// One piece of text on a page. [y] counts down from the top of the page.
class SheetWord {
  const SheetWord(this.text, this.x, this.y, this.width);
  final String text;
  final double x;
  final double y;
  final double width;
  double get center => x + width / 2;
  double get right => x + width;
}

/// One swimmer's row as printed.
class SheetRow {
  SheetRow(this.printedName, this.marks);

  /// As printed, e.g. "Cruz, Ana Marie".
  final String printedName;

  /// Day of the month -> the mark printed in that box ("P", "L/E").
  final Map<int, String> marks;

  /// "Cruz, Ana Marie" -> (first: "Ana Marie", last: "Cruz"). Without a
  /// comma the last word is taken as the surname.
  ({String first, String last}) get nameParts {
    final comma = printedName.indexOf(',');
    if (comma > 0) {
      return (
        first: printedName.substring(comma + 1).trim(),
        last: printedName.substring(0, comma).trim(),
      );
    }
    final words = printedName.trim().split(RegExp(r'\s+'));
    if (words.length < 2) return (first: printedName.trim(), last: '');
    return (
      first: words.sublist(0, words.length - 1).join(' '),
      last: words.last,
    );
  }
}

/// What a sheet said.
class AttendanceSheet {
  AttendanceSheet({
    required this.year,
    required this.month,
    required this.rows,
  });

  /// Read from the sheet's title or the file name. Null when not found.
  final int? year;
  final int? month;
  final List<SheetRow> rows;

  /// Days someone trained (has a Present / Late / Early-Up / Competition /
  /// DNF mark). A blank box on one of these days means Absent.
  Set<int> get trainingDays => {
    for (final r in rows)
      for (final e in r.marks.entries)
        if (const {
          'present',
          'late',
          'early_up',
          'competition',
          'dnf',
        }.contains(markStatus(e.value)))
          e.key,
  };

  /// Marks the app doesn't know (left out of the upload).
  Set<String> get unknownMarks => {
    for (final r in rows)
      for (final m in r.marks.values)
        if (markStatus(m) == null && !isSkipMark(m)) m,
  };

  /// Day -> attendance status for one swimmer, for the training days of
  /// a month with [daysInMonth] days. Unknown and holiday marks are left
  /// out.
  Map<int, String> statusesFor(SheetRow row, int daysInMonth) {
    final out = <int, String>{};
    for (final day in trainingDays) {
      if (day > daysInMonth) continue;
      final mark = row.marks[day];
      if (mark == null) {
        out[day] = 'absent';
      } else {
        final status = markStatus(mark);
        if (status != null) out[day] = status;
      }
    }
    return out;
  }
}

/// The attendance status for a printed mark, or null when it isn't one
/// the app reads. L/E (late or early-up) counts as Late, as in the first
/// import (both count half).
String? markStatus(String mark) {
  final m = mark.trim().toUpperCase().replaceAll(' ', '');
  switch (m) {
    case 'P':
    case '/':
    case '✓':
    case '✔':
    case '1':
      return 'present';
    case 'L/E':
    case 'LE':
    case 'L':
      return 'late';
    case 'E':
    case 'EU':
      return 'early_up';
    case 'A':
    case 'X':
    case '0':
      return 'absent';
    case 'C':
    case 'COMP':
      return 'competition';
    case 'DNF':
      return 'dnf';
  }
  return null;
}

/// Marks that mean "nothing to log" (H = holiday), so they don't show as
/// unknown.
bool isSkipMark(String mark) =>
    const {'H', '-', '–'}.contains(mark.trim().toUpperCase());

const _months = [
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
];

/// "August 2026" / "AUG 2026" -> (2026, 8). Null when there's none.
(int, int)? findMonthYear(String text) {
  final re = RegExp(r'\b([A-Za-z]{3,9})\.?[\s,\-_]+((?:19|20)\d{2})\b');
  for (final m in re.allMatches(text)) {
    final word = m.group(1)!.toLowerCase();
    for (var i = 0; i < 12; i++) {
      final name = _months[i];
      if (word == name || (word.length >= 3 && name.startsWith(word))) {
        if (word.length < 3) continue;
        return (int.parse(m.group(2)!), i + 1);
      }
    }
  }
  return null;
}

/// Pages as sent by swimbasePickPdfWords: [[text, x, y, width], ...] with y
/// counting up. Returned with y counting down, and pieces with spaces
/// split into words (the place of each word is estimated).
List<List<SheetWord>> pagesFromJson(String json) {
  final pages = <List<SheetWord>>[];
  for (final page in jsonDecode(json) as List) {
    final words = <SheetWord>[];
    for (final item in page as List) {
      final list = item as List;
      final text = list[0] as String;
      final x = (list[1] as num).toDouble();
      final y = -(list[2] as num).toDouble();
      final w = (list[3] as num).toDouble();
      words.addAll(splitWords(text, x, y, w));
    }
    pages.add(words);
  }
  return pages;
}

/// Splits "Cruz, Ana" at x..x+w into words, sharing the width by letters.
List<SheetWord> splitWords(String text, double x, double y, double w) {
  if (text.trim().isEmpty) return const [];
  if (!text.contains(RegExp(r'\s'))) return [SheetWord(text, x, y, w)];
  final per = text.isEmpty ? 0.0 : w / text.length;
  final out = <SheetWord>[];
  for (final m in RegExp(r'\S+').allMatches(text)) {
    out.add(
      SheetWord(m.group(0)!, x + m.start * per, y, per * m.group(0)!.length),
    );
  }
  return out;
}

class _Line {
  _Line(this.y, this.words);
  double y;
  final List<SheetWord> words;
}

List<_Line> _lines(Iterable<SheetWord> words, {double tolerance = 3}) {
  final sorted = words.toList()..sort((a, b) => a.y.compareTo(b.y));
  final lines = <_Line>[];
  for (final w in sorted) {
    if (lines.isNotEmpty && (w.y - lines.last.y).abs() <= tolerance) {
      lines.last.words.add(w);
    } else {
      lines.add(_Line(w.y, [w]));
    }
  }
  for (final l in lines) {
    l.words.sort((a, b) => a.x.compareTo(b.x));
  }
  return lines;
}

final _digits = RegExp(r'^\d{1,2}$');

/// Finds the row of day numbers (1 2 3 4 5 ... at least 28) and returns
/// day -> middle of its column.
Map<int, double>? _dayColumns(List<_Line> lines) {
  for (final line in lines) {
    final nums = line.words.where((w) => _digits.hasMatch(w.text)).toList();
    if (nums.length < 28) continue;
    final cols = <int, double>{};
    var expect = 1;
    for (final w in nums) {
      final d = int.parse(w.text);
      if (d == expect) {
        cols[d] = w.center;
        expect++;
      } else if (cols.isNotEmpty) {
        // Row numbers or totals after the days.
        if (d == 1 && cols.length >= 28) break;
      }
    }
    if (cols.length >= 28) return cols;
  }
  return null;
}

/// Reads the sheet. [fileName] helps find the month when the page has no
/// "August 2026" title.
AttendanceSheet parseAttendanceSheet(
  List<List<SheetWord>> pages, {
  String fileName = '',
}) {
  int? year;
  int? month;
  Map<int, double>? cols;
  final rows = <String, SheetRow>{};
  final order = <String>[];

  for (final page in pages) {
    final lines = _lines(page);
    if (month == null) {
      for (final l in lines) {
        final found = findMonthYear(l.words.map((w) => w.text).join(' '));
        if (found != null) {
          (year, month) = found;
          break;
        }
      }
    }
    cols = _dayColumns(lines) ?? cols;
    if (cols == null) continue;

    final xs = cols.values.toList()..sort();
    var step = double.infinity;
    for (var i = 1; i < xs.length; i++) {
      final gap = xs[i] - xs[i - 1];
      if (gap > 0 && gap < step) step = gap;
    }
    if (step == double.infinity) step = 14;
    final reach = step * 0.55;
    final first = xs.first - reach;
    final last = xs.last + reach;

    // Names: the words left of the first day column, line by line.
    final anchors = <({double y, String name, Map<int, String> marks})>[];
    for (final l in _lines(page.where((w) => w.right <= first + 1))) {
      final words = l.words.map((w) => w.text).toList();
      // Row numbers ("12", "12.") and a "#" heading.
      while (words.isNotEmpty &&
          RegExp(r'^(#|No\.?|\d+\.?)$').hasMatch(words.first)) {
        words.removeAt(0);
      }
      anchors.add((y: l.y, name: words.join(' ').trim(), marks: {}));
    }
    if (anchors.isEmpty) continue;

    for (final w in page) {
      if (w.right <= first + 1 || w.center > last) continue;
      if (_digits.hasMatch(w.text)) continue; // Day numbers, totals.
      var best = anchors.first;
      for (final a in anchors) {
        if ((a.y - w.y).abs() < (best.y - w.y).abs()) best = a;
      }
      if ((best.y - w.y).abs() > 4) continue;
      var day = 0;
      var dist = double.infinity;
      cols.forEach((d, x) {
        final dd = (x - w.center).abs();
        if (dd < dist) {
          dist = dd;
          day = d;
        }
      });
      if (dist > reach) continue;
      final old = best.marks[day];
      best.marks[day] = old == null ? w.text : '$old${w.text}';
    }

    for (final a in anchors) {
      final name = a.name
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceAll(RegExp(r'^[\s,]+|[\s,]+$'), '');
      if (!_isSwimmerName(name)) continue;
      final key = name.toLowerCase();
      final row = rows[key];
      if (row == null) {
        rows[key] = SheetRow(name, Map.of(a.marks));
        order.add(key);
      } else {
        // Same name twice (e.g. on two pages): keep both sets of marks.
        a.marks.forEach((d, m) => row.marks.putIfAbsent(d, () => m));
      }
    }
  }

  if (month == null) {
    final name = fileName.replaceAll(RegExp(r'[_.]'), ' ');
    final found = findMonthYear(name) ?? _looseMonthYear(name);
    if (found != null) (year, month) = found;
  }
  return AttendanceSheet(
    year: year,
    month: month,
    rows: [for (final k in order) rows[k]!],
  );
}

/// "Varsity Attendance of April - Attendance Varsity 2026": a full month
/// name anywhere and a year anywhere.
(int, int)? _looseMonthYear(String text) {
  final year = RegExp(r'\b((?:19|20)\d{2})\b').firstMatch(text);
  if (year == null) return null;
  for (final word in text.toLowerCase().split(RegExp(r'[^a-z]+'))) {
    final i = _months.indexOf(word);
    if (i >= 0) return (int.parse(year.group(1)!), i + 1);
  }
  return null;
}

bool _isSwimmerName(String name) {
  if (!RegExp(r'[A-Za-z]{2}').hasMatch(name)) return false;
  final lower = name.toLowerCase();
  const headings = [
    'total',
    'swimmer',
    'name',
    'names',
    'athlete',
    'athletes',
    'insert',
    'present',
    'absent',
    'legend',
    'attendance',
    'day',
    'days',
  ];
  final firstWord = lower.split(RegExp(r'[\s,:]+')).first;
  if (headings.contains(firstWord)) return false;
  if (_months.contains(firstWord)) return false;
  // Weekday letters row ("M T W ..."): no real names that short.
  if (!RegExp(r'[A-Za-z]{2}').hasMatch(name.replaceAll(' ', ''))) {
    return false;
  }
  return true;
}

/// Finds the club swimmer for a printed row, trying "Last, First" and,
/// without a comma, both name orders.
String? matchSheetRow(
  SheetRow row,
  List<NamedSwimmer> swimmers,
  Map<String, String> aliases,
) {
  final parts = row.nameParts;
  final found = matchName(parts.first, parts.last, swimmers, aliases);
  if (found != null || row.printedName.contains(',')) return found;
  // "Cruz Ana" (surname first, no comma).
  final words = row.printedName.trim().split(RegExp(r'\s+'));
  if (words.length < 2) return null;
  return matchName(words.sublist(1).join(' '), words.first, swimmers, aliases);
}

/// A printed name part tidied for the Add swimmer form: "MARCO ANTONIO, P."
/// -> "Marco Antonio P.". Names already in mixed case keep their capitals.
String tidyNamePart(String s) {
  final plain = s.replaceAll(',', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (plain != plain.toUpperCase()) return plain;
  return plain.toLowerCase().replaceAllMapped(
    RegExp(r"(^|[\s\-'])([a-z])"),
    (m) => '${m.group(1)}${m.group(2)!.toUpperCase()}',
  );
}
