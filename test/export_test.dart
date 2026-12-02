import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/export/export.dart';

void main() {
  test('CSV quotes cells with commas and quotes', () {
    final csv = toCsv([
      ['Club', 'Note'],
      ['BL, Alabang', 'say "hi"'],
    ]);
    expect(csv, '﻿Club,Note\r\n"BL, Alabang","say ""hi"""\r\n');
  });

  test('printable table escapes HTML and bolds the total', () {
    final html = printableTable(
      title: 'A & B',
      subtitle: 'x',
      rows: [
        ['Club', 'n'],
        ['<b>', '1'],
        ['Total', '1'],
      ],
      boldLastRow: true,
    );
    expect(html, contains('A &amp; B'));
    expect(html, contains('&lt;b&gt;'));
    expect(html, contains('<tr class="total"><td>Total'));
  });
}
