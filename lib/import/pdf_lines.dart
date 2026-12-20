// Turns the text pieces of a PDF page into lines, the same way
// web/pdf_text.js does in the web app, so the Hy-Tek and attendance
// readers get the same text on phones as on the website.

import 'dart:convert' show jsonEncode;

import '../hytek.dart' show seasonalWordsMarker;

/// One piece of text on a PDF page. [y] counts up from the bottom of
/// the page (as in PDF files); [size] is about the font size.
class PdfTextPiece {
  const PdfTextPiece(this.str, this.x, this.y, this.w, this.size);
  final String str;
  final double x;
  final double y;
  final double w;
  final double size;
}

/// One character on the page and the box around it.
class PdfChar {
  const PdfChar(this.char, this.left, this.top, this.right, this.bottom);
  final String char;
  final double left;
  final double top;
  final double right;
  final double bottom;
}

// Letters that sit on the line (no tail below it), used to find where
// the line is.
final _onLine = RegExp('[A-Z0-9a-fhikl-ortuvwxz]');

/// Joins single characters (what the phone's PDF reader gives) into
/// words, like the pieces the web's PDF reader gives.
List<PdfTextPiece> piecesFromChars(List<PdfChar> chars) {
  final pieces = <PdfTextPiece>[];
  final word = <PdfChar>[];
  // Height of the last letter or number seen, for words that are only
  // dashes or dots (whose boxes are tiny).
  var tall = 0.0;

  void flush() {
    if (word.isEmpty) return;
    final str = word.map((c) => c.char).join();
    final left = word.map((c) => c.left).reduce((a, b) => a < b ? a : b);
    final right = word.map((c) => c.right).reduce((a, b) => a > b ? a : b);
    final steady = word.where((c) => _onLine.hasMatch(c.char)).toList();
    var height = 0.0;
    for (final c in steady) {
      final h = c.top - c.bottom;
      if (h > height) height = h;
    }
    final double base;
    if (steady.isNotEmpty) {
      base = steady.map((c) => c.bottom).reduce((a, b) => a < b ? a : b);
    } else {
      // Dashes sit around the middle of a letter.
      final mid =
          word.map((c) => (c.top + c.bottom) / 2).reduce((a, b) => a + b) /
          word.length;
      base = tall > 0 ? mid - tall * 0.35 : mid;
      height = tall;
    }
    // Capital letters and numbers are about 0.7 of the font size.
    final size = height > 0 ? height / 0.7 : 8.0;
    pieces.add(PdfTextPiece(str, left, base, right - left, size));
    word.clear();
  }

  for (final c in chars) {
    if (c.char.trim().isEmpty || c.right <= c.left && c.top <= c.bottom) {
      flush();
      continue;
    }
    if (_onLine.hasMatch(c.char) && c.top - c.bottom > 0) {
      tall = c.top - c.bottom;
    }
    if (word.isNotEmpty) {
      final last = word.last;
      final h = [
        last.top - last.bottom,
        c.top - c.bottom,
        tall,
        1.0,
      ].reduce((a, b) => a > b ? a : b);
      final sameLine =
          (c.bottom - last.bottom).abs() < h * 0.6 ||
          (c.top - last.top).abs() < h * 0.6;
      final gap = c.left - last.right;
      if (!sameLine || gap > h || gap < -h) flush();
    }
    word.add(c);
  }
  flush();
  return pieces;
}

String _rstrip(String s) => s.replaceFirst(RegExp(r'\s+$'), '');

List<String> _groupLines(List<PdfTextPiece> items) {
  final sorted = [...items]
    ..sort((a, b) {
      final c = b.y.compareTo(a.y);
      return c != 0 ? c : a.x.compareTo(b.x);
    });
  final lines = <(double, List<PdfTextPiece>)>[];
  for (final it in sorted) {
    if (lines.isNotEmpty) {
      final tol = it.size * 0.3 > 1.5 ? it.size * 0.3 : 1.5;
      if ((lines.last.$1 - it.y).abs() <= tol) {
        lines.last.$2.add(it);
        continue;
      }
    }
    lines.add((it.y, [it]));
  }
  final letterEnd = RegExp(r'[A-Za-z.]$');
  final letterStart = RegExp('^[A-Za-z]');
  return lines.map((line) {
    final parts = [...line.$2]..sort((a, b) => a.x.compareTo(b.x));
    var out = '';
    double? end;
    for (final it in parts) {
      if (end != null) {
        final gap = it.x - end;
        final charW = it.size * 0.5 > 1 ? it.size * 0.5 : 1.0;
        if (gap > charW * 0.25) {
          out += ' ' * (gap / charW).round().clamp(1, 40);
        } else if (letterEnd.hasMatch(out) != letterStart.hasMatch(it.str) &&
            RegExp(r'\S$').hasMatch(out) &&
            RegExp(r'^\S').hasMatch(it.str)) {
          // A long name can run into the age ("Emmanuel17").
          out += ' ';
        }
      }
      out += it.str;
      end = it.x + it.w;
    }
    return _rstrip(out);
  }).toList();
}

final _header = RegExp(r'^\(?\s*(#\s*\d+|Event\s+\d+)\b', caseSensitive: false);

// Some Hy-Tek reports print 2 or 3 columns side by side. Each column
// starts at the x where its event titles start, so the page is cut there
// and read one column at a time.
List<double> _columnStarts(List<PdfTextPiece> items) {
  // On phones the text comes word by word, so "Event 101" is two pieces:
  // an "Event" followed on the same line by a number counts too.
  bool isTitle(PdfTextPiece it) {
    if (_header.hasMatch(it.str)) return true;
    if (!RegExp(r'^\(?Event$', caseSensitive: false).hasMatch(it.str.trim())) {
      return false;
    }
    return items.any(
      (n) =>
          (n.y - it.y).abs() <= 1.5 &&
          n.x > it.x &&
          n.x - (it.x + it.w) < 3 * it.size &&
          RegExp(r'^\d+[A-Z]?$').hasMatch(n.str.trim()),
    );
  }

  final xs = [
    for (final it in items)
      if (isTitle(it)) it.x,
  ]..sort();
  final starts = <double>[];
  for (final x in xs) {
    if (starts.isEmpty || x - starts.last > 100) starts.add(x);
  }
  return starts;
}

final _placeNumber = RegExp(r'^\*?\d{1,3}$');

/// True when the page has result rows (a place number) starting at each
/// column start after the first, so a column layout seen on another page
/// fits this one too.
bool _hasRowsAt(List<PdfTextPiece> items, List<double> starts) => starts
    .skip(1)
    .every(
      (s) =>
          items
              .where(
                (it) =>
                    _placeNumber.hasMatch(it.str.trim()) &&
                    it.x >= s - 3 &&
                    it.x <= s + 25,
              )
              .length >=
          3,
    );

/// The lines of one page, top to bottom. [docStarts] are the columns found
/// on the page of the PDF with the most of them: most pages of a 2-column
/// report only have event titles in the left column (the right column
/// carries on an event), so they use those.
List<String> pageLines(
  List<PdfTextPiece> pageItems, [
  List<double> docStarts = const [],
]) {
  final items = pageItems.where((it) => it.str.trim().isNotEmpty).toList();
  var starts = _columnStarts(items);
  if (starts.length < 2 &&
      docStarts.length >= 2 &&
      _hasRowsAt(items, docStarts)) {
    starts = docStarts;
  }
  if (starts.length < 2) return _groupLines(items);

  // The page heading spans the whole page, so it is kept together above
  // the columns.
  var top = double.negativeInfinity;
  for (final it in items) {
    if (RegExp('HY-TEK', caseSensitive: false).hasMatch(it.str) && it.y > top) {
      top = it.y;
    }
  }
  var headBottom = double.infinity;
  if (top > double.negativeInfinity) {
    headBottom = top - 30;
    for (final it in items) {
      if (RegExp(r'^Results\b', caseSensitive: false).hasMatch(it.str.trim()) &&
          it.y < top &&
          it.y > top - 60 &&
          it.y - 1 < headBottom) {
        headBottom = it.y - 1;
      }
    }
  }
  final head = <PdfTextPiece>[];
  final columns = [for (final _ in starts) <PdfTextPiece>[]];
  for (final it in items) {
    if (it.y >= headBottom) {
      head.add(it);
      continue;
    }
    var col = 0;
    for (var i = 0; i < starts.length; i++) {
      if (it.x >= starts[i] - 3) col = i;
    }
    columns[col].add(it);
  }
  return [..._groupLines(head), for (final c in columns) ..._groupLines(c)];
}

/// The whole text of a PDF, page after page.
String textFromPages(List<List<PdfTextPiece>> pages) {
  var docStarts = <double>[];
  for (final p in pages) {
    final starts = _columnStarts(
      p.where((it) => it.str.trim().isNotEmpty).toList(),
    );
    if (starts.length > docStarts.length) docStarts = starts;
  }
  final text = pages.map((p) => pageLines(p, docStarts).join('\n')).join('\n');
  // A Team Manager Seasonal Spreadsheet Report puts its times in columns,
  // so the reader also needs where each word sits (parseSeasonalReport).
  if (RegExp(
    r'Seasonal\s+Spreadsheet\s+Report',
    caseSensitive: false,
  ).hasMatch(text)) {
    return '$text\n$seasonalWordsMarker${jsonEncode(wordsFromPages(pages))}';
  }
  return text;
}

/// The pieces as JSON-ready lists of [text, x, y, width] per page (what
/// the attendance sheet reader takes).
List<List<List<Object>>> wordsFromPages(List<List<PdfTextPiece>> pages) {
  double round(double n) => (n * 10).round() / 10;
  return [
    for (final items in pages)
      [
        for (final it in items)
          if (it.str.trim().isNotEmpty)
            [it.str, round(it.x), round(it.y), round(it.w)],
      ],
  ];
}
