import 'dart:typed_data';

import 'export.dart' show htmlEscape;
import 'zip.dart';

/// A simple report that can be saved as a Word file (.docx) or shown as a
/// printable page (to save as PDF): a few title lines, then headings,
/// short paragraphs and tables, in order.
class ReportDoc {
  ReportDoc({
    required this.titleLines,
    required this.blocks,
    this.headerText = '',
    this.footerText = '',
  });

  /// The lines at the top of the first page, centred: the first one big.
  final List<String> titleLines;
  final List<ReportBlock> blocks;

  /// Shown at the top of every page in Word (the coach can add a logo
  /// there) and in the browser's print header area.
  final String headerText;

  /// Shown at the bottom of every page, before the page number.
  final String footerText;
}

sealed class ReportBlock {}

/// A section heading. [level] 1 is a big heading, 2 a smaller one.
class ReportHeading extends ReportBlock {
  ReportHeading(this.text, {this.level = 1});
  final String text;
  final int level;
}

class ReportParagraph extends ReportBlock {
  ReportParagraph(this.text, {this.bold = false, this.italic = false});
  final String text;
  final bool bold;
  final bool italic;
}

/// A table with a header row. [widths] are the share of the page width
/// each column gets (any numbers; they are scaled). [rightAligned] lists
/// the columns lined up on the right (times, points). Rows listed in
/// [boldRows] (0 = first body row) are bold, e.g. a swimmer's name row.
class ReportTable extends ReportBlock {
  ReportTable({
    required this.header,
    required this.rows,
    required this.widths,
    this.rightAligned = const {},
    this.boldRows = const {},
    this.shadedRows = const {},
  });
  final List<String> header;
  final List<List<String>> rows;
  final List<num> widths;
  final Set<int> rightAligned;
  final Set<int> boldRows;
  final Set<int> shadedRows;
}

/// Starts the next block on a new page.
class ReportPageBreak extends ReportBlock {}

// ---------------------------------------------------------------------
// Printable page (PDF)
// ---------------------------------------------------------------------

/// The report as a web page made for printing. The browser's print window
/// can save it as a PDF.
String reportToHtml(ReportDoc doc) {
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write(
      '<title>${htmlEscape(doc.titleLines.isEmpty ? 'Report' : doc.titleLines.join(' - '))}</title>',
    )
    ..write('<style>')
    ..write('@page{margin:16mm 14mm}')
    ..write(
      'body{font-family:Arial,Helvetica,sans-serif;color:#0B1220;margin:0;'
      'font-size:11px}',
    )
    ..write('.top{text-align:center;margin-bottom:14px}')
    ..write('.top div{margin:2px 0}.top .t0{font-size:18px;font-weight:bold}')
    ..write('.top .t1{font-size:13px}.top .t2{font-size:14px;font-weight:bold}')
    ..write(
      'h1{font-size:14px;margin:18px 0 6px;padding-bottom:3px;'
      'border-bottom:2px solid #007BFF;text-transform:uppercase}',
    )
    ..write('h2{font-size:12px;margin:12px 0 4px}')
    ..write('p{margin:4px 0}')
    ..write(
      'table{border-collapse:collapse;width:100%;margin:4px 0 10px;'
      'page-break-inside:auto}',
    )
    ..write('tr{page-break-inside:avoid}')
    ..write('th,td{border:1px solid #c9d3e3;padding:3px 6px;text-align:left}')
    ..write('th{background:#e8f1ff}td.r,th.r{text-align:right}')
    ..write('tr.b td{font-weight:bold}tr.s td{background:#f3f6fb}')
    ..write('.pb{page-break-before:always}')
    ..write('.foot{margin-top:18px;color:#777;font-size:9px;text-align:center}')
    ..write('</style></head><body>')
    ..write('<div class="top">');
  for (var i = 0; i < doc.titleLines.length; i++) {
    b.write(
      '<div class="t${i > 2 ? 1 : i}">${htmlEscape(doc.titleLines[i])}</div>',
    );
  }
  b.write('</div>');
  var breakNext = false;
  for (final block in doc.blocks) {
    final cls = breakNext ? ' class="pb"' : '';
    switch (block) {
      case ReportPageBreak():
        breakNext = true;
        continue;
      case ReportHeading(:final text, :final level):
        final tag = level <= 1 ? 'h1' : 'h2';
        b.write('<$tag$cls>${htmlEscape(text)}</$tag>');
      case ReportParagraph(:final text, :final bold, :final italic):
        var t = htmlEscape(text);
        if (bold) t = '<b>$t</b>';
        if (italic) t = '<i>$t</i>';
        b.write('<p$cls>$t</p>');
      case ReportTable():
        final total = block.widths.fold<num>(0, (a, w) => a + w);
        b.write('<table$cls><colgroup>');
        for (final w in block.widths) {
          b.write(
            '<col style="width:${(w * 100 / total).toStringAsFixed(1)}%">',
          );
        }
        b.write('</colgroup><thead><tr>');
        for (var c = 0; c < block.header.length; c++) {
          final r = block.rightAligned.contains(c) ? ' class="r"' : '';
          b.write('<th$r>${htmlEscape(block.header[c])}</th>');
        }
        b.write('</tr></thead><tbody>');
        for (var i = 0; i < block.rows.length; i++) {
          final classes = [
            if (block.boldRows.contains(i)) 'b',
            if (block.shadedRows.contains(i)) 's',
          ];
          b.write(
            classes.isEmpty ? '<tr>' : '<tr class="${classes.join(' ')}">',
          );
          for (var c = 0; c < block.rows[i].length; c++) {
            final r = block.rightAligned.contains(c) ? ' class="r"' : '';
            b.write('<td$r>${htmlEscape(block.rows[i][c])}</td>');
          }
          b.write('</tr>');
        }
        b.write('</tbody></table>');
    }
    breakNext = false;
  }
  if (doc.footerText.isNotEmpty) {
    b.write('<div class="foot">${htmlEscape(doc.footerText)}</div>');
  }
  b.write('</body></html>');
  return b.toString();
}

// ---------------------------------------------------------------------
// Word (.docx)
// ---------------------------------------------------------------------

/// Text made safe inside Word's XML.
String _x(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    // Characters XML doesn't allow at all.
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

const _wNs =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"';

// Letter paper with 0.75" side margins: 12240 x 15840 twentieths of a
// point; the text is 12240 - 2 x 1080 = 10080 wide.
const _textWidth = 10080;

String _run(String text, {bool bold = false, bool italic = false, int? size}) {
  final props = [
    if (bold) '<w:b/>',
    if (italic) '<w:i/>',
    if (size != null) '<w:sz w:val="$size"/><w:szCs w:val="$size"/>',
  ].join();
  return '<w:r>${props.isEmpty ? '' : '<w:rPr>$props</w:rPr>'}'
      '<w:t xml:space="preserve">${_x(text)}</w:t></w:r>';
}

String _para(
  String text, {
  String? style,
  bool bold = false,
  bool italic = false,
  int? size,
  String? align,
  bool pageBreakBefore = false,
  int? spaceAfter,
}) {
  final pPr = [
    if (style != null) '<w:pStyle w:val="$style"/>',
    if (pageBreakBefore) '<w:pageBreakBefore/>',
    if (spaceAfter != null) '<w:spacing w:after="$spaceAfter"/>',
    if (align != null) '<w:jc w:val="$align"/>',
  ].join();
  return '<w:p>${pPr.isEmpty ? '' : '<w:pPr>$pPr</w:pPr>'}'
      '${text.isEmpty ? '' : _run(text, bold: bold, italic: italic, size: size)}</w:p>';
}

String _table(ReportTable t) {
  final total = t.widths.fold<num>(0, (a, w) => a + w);
  final widths = [for (final w in t.widths) (w * _textWidth / total).round()];
  const border = 'w:val="single" w:sz="4" w:space="0" w:color="C9D3E3"';
  final b = StringBuffer()
    ..write('<w:tbl><w:tblPr><w:tblW w:w="$_textWidth" w:type="dxa"/>')
    ..write('<w:tblLayout w:type="fixed"/>')
    ..write(
      '<w:tblBorders><w:top $border/><w:left $border/><w:bottom $border/>'
      '<w:right $border/><w:insideH $border/><w:insideV $border/></w:tblBorders>',
    )
    ..write(
      '<w:tblCellMar><w:left w:w="80" w:type="dxa"/>'
      '<w:right w:w="80" w:type="dxa"/></w:tblCellMar>',
    )
    ..write('</w:tblPr><w:tblGrid>');
  for (final w in widths) {
    b.write('<w:gridCol w:w="$w"/>');
  }
  b.write('</w:tblGrid>');

  void row(
    List<String> cells, {
    bool header = false,
    bool bold = false,
    bool shaded = false,
  }) {
    b.write('<w:tr>');
    if (header) {
      b.write('<w:trPr><w:tblHeader/><w:cantSplit/></w:trPr>');
    } else {
      b.write('<w:trPr><w:cantSplit/></w:trPr>');
    }
    for (var c = 0; c < widths.length; c++) {
      final text = c < cells.length ? cells[c] : '';
      final fill = header ? 'E8F1FF' : (shaded ? 'F3F6FB' : null);
      b.write(
        '<w:tc><w:tcPr><w:tcW w:w="${widths[c]}" w:type="dxa"/>'
        '${fill == null ? '' : '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>'}'
        '</w:tcPr>',
      );
      b.write(
        _para(
          text,
          style: 'TableText',
          bold: header || bold,
          align: t.rightAligned.contains(c) ? 'right' : null,
        ),
      );
      b.write('</w:tc>');
    }
    b.write('</w:tr>');
  }

  row(t.header, header: true);
  for (var i = 0; i < t.rows.length; i++) {
    row(
      t.rows[i],
      bold: t.boldRows.contains(i),
      shaded: t.shadedRows.contains(i),
    );
  }
  b.write('</w:tbl>');
  return b.toString();
}

String _documentXml(ReportDoc doc) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<w:document $_wNs><w:body>');
  for (var i = 0; i < doc.titleLines.length; i++) {
    final size = switch (i) {
      0 => 32,
      2 => 26,
      _ => 22,
    };
    b.write(
      _para(
        doc.titleLines[i],
        align: 'center',
        bold: i != 1,
        size: size,
        spaceAfter: i == doc.titleLines.length - 1 ? 240 : 40,
      ),
    );
  }
  var breakNext = false;
  for (final block in doc.blocks) {
    switch (block) {
      case ReportPageBreak():
        breakNext = true;
        continue;
      case ReportHeading(:final text, :final level):
        b.write(
          _para(
            text,
            style: level <= 1 ? 'Heading1' : 'Heading2',
            pageBreakBefore: breakNext,
          ),
        );
      case ReportParagraph(:final text, :final bold, :final italic):
        b.write(
          _para(text, bold: bold, italic: italic, pageBreakBefore: breakNext),
        );
      case ReportTable():
        if (breakNext) b.write(_para('', pageBreakBefore: true));
        b.write(_table(block));
        // Word needs a paragraph after a table; it also gives a gap.
        b.write(_para('', style: 'Gap'));
    }
    breakNext = false;
  }
  b
    ..write('<w:sectPr>')
    ..write('<w:headerReference w:type="default" r:id="rIdHeader"/>')
    ..write('<w:footerReference w:type="default" r:id="rIdFooter"/>')
    ..write('<w:pgSz w:w="12240" w:h="15840"/>')
    ..write(
      '<w:pgMar w:top="1080" w:right="1080" w:bottom="1080" w:left="1080" '
      'w:header="500" w:footer="500" w:gutter="0"/>',
    )
    ..write('</w:sectPr></w:body></w:document>');
  return b.toString();
}

String _headerXml(ReportDoc doc) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:hdr $_wNs>'
    '<w:p><w:pPr><w:pStyle w:val="Header"/></w:pPr>'
    '${doc.headerText.isEmpty ? '' : _run(doc.headerText)}</w:p>'
    '</w:hdr>';

String _field(String code) =>
    '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
    '<w:r><w:instrText xml:space="preserve"> $code </w:instrText></w:r>'
    '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
    '<w:r><w:t>1</w:t></w:r>'
    '<w:r><w:fldChar w:fldCharType="end"/></w:r>';

String _footerXml(ReportDoc doc) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:ftr $_wNs>'
    '<w:p><w:pPr><w:pStyle w:val="Footer"/></w:pPr>'
    '${doc.footerText.isEmpty ? '' : _run('${doc.footerText}    ')}'
    '${_run('Page ')}${_field('PAGE')}${_run(' of ')}${_field('NUMPAGES')}'
    '</w:p></w:ftr>';

const _stylesXml =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
    '<w:docDefaults><w:rPrDefault><w:rPr>'
    '<w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:eastAsia="Arial" w:cs="Arial"/>'
    '<w:color w:val="0B1220"/><w:sz w:val="20"/><w:szCs w:val="20"/>'
    '<w:lang w:val="en-PH"/></w:rPr></w:rPrDefault>'
    '<w:pPrDefault><w:pPr><w:spacing w:after="60" w:line="240" w:lineRule="auto"/>'
    '</w:pPr></w:pPrDefault></w:docDefaults>'
    '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
    '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/>'
    '<w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
    '<w:pPr><w:keepNext/><w:spacing w:before="280" w:after="100"/>'
    '<w:pBdr><w:bottom w:val="single" w:sz="12" w:space="2" w:color="007BFF"/></w:pBdr>'
    '<w:outlineLvl w:val="0"/></w:pPr>'
    '<w:rPr><w:b/><w:caps/><w:sz w:val="26"/><w:szCs w:val="26"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/>'
    '<w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
    '<w:pPr><w:keepNext/><w:spacing w:before="200" w:after="60"/><w:outlineLvl w:val="1"/></w:pPr>'
    '<w:rPr><w:b/><w:sz w:val="22"/><w:szCs w:val="22"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:customStyle="1" w:styleId="TableText"><w:name w:val="Table Text"/>'
    '<w:basedOn w:val="Normal"/><w:pPr><w:spacing w:before="20" w:after="20"/></w:pPr>'
    '<w:rPr><w:sz w:val="18"/><w:szCs w:val="18"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:customStyle="1" w:styleId="Gap"><w:name w:val="Gap"/>'
    '<w:basedOn w:val="Normal"/><w:pPr><w:spacing w:after="0"/></w:pPr>'
    '<w:rPr><w:sz w:val="12"/><w:szCs w:val="12"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Header"><w:name w:val="header"/>'
    '<w:basedOn w:val="Normal"/><w:pPr><w:jc w:val="right"/></w:pPr>'
    '<w:rPr><w:color w:val="555555"/><w:sz w:val="16"/><w:szCs w:val="16"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Footer"><w:name w:val="footer"/>'
    '<w:basedOn w:val="Normal"/><w:pPr><w:jc w:val="center"/></w:pPr>'
    '<w:rPr><w:color w:val="777777"/><w:sz w:val="16"/><w:szCs w:val="16"/></w:rPr></w:style>'
    '</w:styles>';

const _contentTypes =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
    '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
    '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>'
    '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>'
    '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
    '</Types>';

const _rootRels =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
    '</Relationships>';

const _documentRels =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
    '<Relationship Id="rIdHeader" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>'
    '<Relationship Id="rIdFooter" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>'
    '</Relationships>';

String _coreXml(ReportDoc doc) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
    'xmlns:dc="http://purl.org/dc/elements/1.1/">'
    '<dc:title>${_x(doc.titleLines.join(' - '))}</dc:title>'
    '<dc:creator>SwimHQ</dc:creator>'
    '</cp:coreProperties>';

/// The report as a Word file (.docx), ready to download.
Uint8List reportToDocx(ReportDoc doc) => makeZip({
  '[Content_Types].xml': _contentTypes,
  '_rels/.rels': _rootRels,
  'word/document.xml': _documentXml(doc),
  'word/_rels/document.xml.rels': _documentRels,
  'word/styles.xml': _stylesXml,
  'word/header1.xml': _headerXml(doc),
  'word/footer1.xml': _footerXml(doc),
  'docProps/core.xml': _coreXml(doc),
});

/// The MIME type of a .docx file.
const docxMimeType =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
