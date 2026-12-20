import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/import/pdf_lines.dart';

/// Letters 5 wide and 7 tall (font size 10), one after another from [x]
/// on the line at [y], with a space box where the text has a space.
List<PdfChar> word(String s, double x, double y, {double step = 5.6}) => [
  for (var i = 0; i < s.length; i++)
    s[i] == ' '
        ? PdfChar(' ', x + i * step, y, x + i * step, y)
        : s[i] == '-'
        ? PdfChar('-', x + i * step, y + 3, x + i * step + 3, y + 2)
        : PdfChar(s[i], x + i * step, y + 7, x + i * step + 5, y),
];

void main() {
  test('joins characters into words, split at spaces', () {
    final pieces = piecesFromChars(word('Men 17-17 200 IM', 10, 500));
    expect(pieces.map((p) => p.str), ['Men', '17-17', '200', 'IM']);
    expect(pieces.first.y, 500);
    expect(pieces.first.size, closeTo(10, 0.1));
  });

  test('a narrow 1 does not split a time', () {
    // "1" has a thin box with room on its right.
    final chars = [
      const PdfChar('1', 10, 507, 12, 500),
      ...word(':48.09', 15.6, 500),
    ];
    expect(piecesFromChars(chars).map((p) => p.str), ['1:48.09']);
  });

  test('dashes alone stay on their line', () {
    final pieces = piecesFromChars([
      ...word('XSSC', 10, 500),
      ...word('---', 100, 500),
    ]);
    expect(pieces.map((p) => p.str), ['XSSC', '---']);
    expect(pageLines(pieces), [startsWith('XSSC')]);
    expect(pageLines(pieces).single, endsWith('---'));
  });

  test('lines go top to bottom with gaps kept as spaces', () {
    final pieces = piecesFromChars([
      ...word('Lower', 10, 400),
      ...word('Top', 10, 500),
      ...word('Right', 60, 500),
    ]);
    final lines = pageLines(pieces);
    expect(lines.length, 2);
    expect(lines.first, matches(RegExp(r'^Top {2,}Right$')));
    expect(lines.last, 'Lower');
  });

  test('two-column Hy-Tek pages are read one column at a time', () {
    final pieces = piecesFromChars([
      ...word('HY-TEK', 10, 800),
      ...word('#1 Boys 50 Free', 10, 700),
      ...word('#2 Girls 50 Free', 300, 700),
      ...word('Left row', 10, 690),
      ...word('Right row', 300, 690),
    ]);
    expect(pageLines(pieces), [
      'HY-TEK',
      startsWith('#1 Boys'),
      'Left row',
      startsWith('#2 Girls'),
      'Right row',
    ]);
  });

  test('a page whose right column carries on an event uses the columns '
      'of the other pages', () {
    // Page 1 has event titles in both columns; page 2 only on the left,
    // the right column carrying on an event from page 1.
    final page1 = piecesFromChars([
      ...word('HY-TEK', 10, 800),
      ...word('Event 1 Boys 50 Free', 18, 700),
      ...word('Event 2 Girls 50 Free', 310, 700),
      for (var i = 1; i <= 3; i++) ...[
        ...word('$i Left, Ann 9 A 40.0$i', 18, 700.0 - 10 * i),
        ...word('$i Right, Bo 9 B 50.0$i', 312, 700.0 - 10 * i),
      ],
    ]);
    final page2 = piecesFromChars([
      ...word('HY-TEK', 10, 800),
      ...word('Event 3 Boys 50 Back', 18, 700),
      for (var i = 4; i <= 6; i++) ...[
        // The two columns' rows sit a little off each other.
        ...word('$i Back, Cy 9 C 45.0$i', 18, 700.0 - 10 * i),
        ...word('$i Right, Di 9 D 55.0$i', 312, 701.5 - 10 * i),
      ],
    ]);
    final lines = textFromPages([page1, page2]).split('\n');
    final back = lines.indexWhere((l) => l.startsWith('Event 3'));
    expect(lines.sublist(back + 1, back + 4), [
      for (var i = 4; i <= 6; i++) startsWith('$i Back, Cy'),
    ]);
    expect(lines.skip(back + 4).take(3), [
      for (var i = 4; i <= 6; i++) startsWith('$i Right, Di'),
    ]);
  });

  test('words for the attendance reader', () {
    final pages = [piecesFromChars(word('P A', 10.04, 100))];
    expect(wordsFromPages(pages), [
      [
        ['P', 10.0, 100.0, 5.0],
        ['A', 21.2, 100.0, 5.0],
      ],
    ]);
  });
}
