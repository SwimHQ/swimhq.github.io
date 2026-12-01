export 'save_file_stub.dart' if (dart.library.js_interop) 'save_file_web.dart';

/// One CSV cell: quoted when it has a comma, quote or new line.
String csvCell(Object? v) {
  final s = v?.toString() ?? '';
  if (s.contains(RegExp('[",\n\r]'))) return '"${s.replaceAll('"', '""')}"';
  return s;
}

/// A CSV file Excel opens with the right letters (ñ, é…).
String toCsv(List<List<Object?>> rows) =>
    '﻿${rows.map((r) => r.map(csvCell).join(',')).join('\r\n')}\r\n';

/// Makes text safe to put inside HTML.
String htmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A plain printable page: a title, a line under it, then a table whose
/// first row is the header. The last row is bold when [boldLastRow].
String printableTable({
  required String title,
  required String subtitle,
  required List<List<String>> rows,
  bool boldLastRow = false,
}) {
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write('<title>${htmlEscape(title)}</title><style>')
    ..write('body{font-family:Arial,sans-serif;margin:24px;color:#0B1220}')
    ..write('h1{font-size:20px;margin:0 0 4px}p{margin:0 0 16px;color:#555}')
    ..write('table{border-collapse:collapse;width:100%;font-size:12px}')
    ..write('th,td{border:1px solid #ccc;padding:6px 8px;text-align:right}')
    ..write('th:first-child,td:first-child{text-align:left}')
    ..write('th{background:#eef4ff}tr.total td{font-weight:bold}')
    ..write('</style></head><body>')
    ..write('<h1>${htmlEscape(title)}</h1><p>${htmlEscape(subtitle)}</p>')
    ..write('<table>');
  for (var i = 0; i < rows.length; i++) {
    final tag = i == 0 ? 'th' : 'td';
    final cls = boldLastRow && i == rows.length - 1 && i > 0
        ? ' class="total"'
        : '';
    b.write('<tr$cls>');
    for (final c in rows[i]) {
      b.write('<$tag>${htmlEscape(c)}</$tag>');
    }
    b.write('</tr>');
  }
  b.write('</table></body></html>');
  return b.toString();
}
