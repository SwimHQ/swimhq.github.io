import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../export/report_doc.dart';

/// A report shown on screen the way it prints: black on white paper (in
/// dark mode too), with the same headings, tables and medal colours. A
/// table too wide for the phone slides sideways.
class ReportView extends StatelessWidget {
  const ReportView({super.key, required this.doc});
  final ReportDoc doc;

  static const _ink = Color(0xFF000000);

  /// Print sizes are in points; this makes them readable on a screen.
  static const _scale = 1.35;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFFFFFFF),
      border: Border.all(color: const Color(0xFFD5DBE5)),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: _ink, fontSize: 10 * _scale),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(),
            for (final block in doc.blocks)
              switch (block) {
                ReportPageBreak() => const SizedBox(height: 28),
                ReportText() => _text(block),
                ReportTable() => _table(block),
              },
          ],
        ),
      ),
    ),
  );

  Widget _header() {
    Widget logo(Uint8List? image) => SizedBox(
      width: 56,
      height: 48,
      child: image == null
          ? null
          : Image.memory(
              image,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          logo(doc.schoolLogo),
          Expanded(
            child: Column(
              children: [
                for (final line in doc.headerLines)
                  Text(line, textAlign: TextAlign.center),
              ],
            ),
          ),
          logo(doc.logo),
        ],
      ),
    );
  }

  Widget _text(ReportText t) => Padding(
    padding: EdgeInsets.only(top: t.spaceBefore * _scale, bottom: 6),
    child: Text(
      t.text,
      textAlign: t.center ? TextAlign.center : TextAlign.start,
      style: TextStyle(
        fontSize: t.size * _scale,
        fontWeight: t.bold ? FontWeight.w700 : null,
        fontStyle: t.italic ? FontStyle.italic : null,
        decoration: t.underline ? TextDecoration.underline : null,
        decorationColor: _ink,
      ),
    ),
  );

  Widget _table(ReportTable t) {
    // Room for the words in every column before it starts to slide.
    final least = t.widths.length > 5 ? 760.0 : 0.0;
    final total = t.widths.fold<num>(0, (sum, w) => sum + w);
    final table = Table(
      // The printed shares, but a column of short words ("Bronze") never
      // gets narrower than its longest one: the names make room.
      columnWidths: {
        for (final (i, w) in t.widths.indexed)
          i: w > 20
              ? FlexColumnWidth(w.toDouble())
              : MaxColumnWidth(
                  const IntrinsicColumnWidth(),
                  FractionColumnWidth(w / total),
                ),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
      children: [
        // Two tables side by side have no header line of their own.
        if (t.header.any((c) => c.text.isNotEmpty))
          TableRow(children: [for (final c in t.header) _cell(c, true)]),
        for (final row in t.rows)
          TableRow(children: [for (final c in row) _cell(c, false)]),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth >= least
            ? Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  // A narrow table still fills a phone.
                  width: box.maxWidth < 560
                      ? box.maxWidth
                      : box.maxWidth * t.widthPercent / 100,
                  child: table,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Text('Slide the table sideways to see it all.'),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(width: 860, child: table),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _cell(ReportCell c, bool header) {
    final fill = c.fill;
    // The soft hyphen is only for the printed page.
    final words = c.text.replaceAll('\u00AD', '');
    return Container(
      constraints: const BoxConstraints(minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      alignment: switch (c.align) {
        CellAlign.left => Alignment.centerLeft,
        CellAlign.center => Alignment.center,
        CellAlign.right => Alignment.centerRight,
      },
      decoration: BoxDecoration(
        color: fill == null ? null : Color(int.parse('FF$fill', radix: 16)),
        border: c.border ? Border.all(color: _ink, width: 0.75) : null,
      ),
      child: words.isEmpty
          ? null
          : Text(
              words,
              textAlign: switch (c.align) {
                CellAlign.left => TextAlign.left,
                CellAlign.center => TextAlign.center,
                CellAlign.right => TextAlign.right,
              },
              style: TextStyle(
                fontSize: 9 * _scale,
                fontWeight: c.bold || header ? FontWeight.w700 : null,
                decoration: c.underline || header
                    ? TextDecoration.underline
                    : null,
                decorationColor: _ink,
              ),
            ),
    );
  }
}
