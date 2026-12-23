import 'dart:convert';
import 'dart:typed_data';

import 'export.dart' show htmlEscape;
import 'zip.dart';

/// A simple report that can be saved as a Word file (.docx) or shown as a
/// printable page (to save as PDF): headings, lines of text and tables,
/// in order, split into pages.
///
/// Every page starts with the same header: the school (organisation) logo
/// on the left, [headerLines] in the middle and the club logo on the right.
/// In Word the header is the real page header, so a club double-clicks it
/// to put its logos in.
class ReportDoc {
  ReportDoc({
    required this.title,
    required this.headerLines,
    required this.blocks,
    this.logo,
    this.schoolLogo,
  });

  /// The file's title (shown in the browser tab / Word's properties).
  final String title;
  final List<String> headerLines;
  final List<ReportBlock> blocks;

  /// The club's logo (a PNG) for the right of the header, or null to
  /// leave the space empty.
  final Uint8List? logo;

  /// The school's (organisation's) logo (a PNG) for the left of the
  /// header, or null to leave the space empty.
  final Uint8List? schoolLogo;
}

/// The width and height in pixels of a PNG, or null if it isn't one.
(int, int)? pngSize(Uint8List png) {
  if (png.length < 24 ||
      png[0] != 0x89 ||
      png[1] != 0x50 ||
      png[2] != 0x4e ||
      png[3] != 0x47) {
    return null;
  }
  final d = ByteData.sublistView(png);
  return (d.getUint32(16), d.getUint32(20));
}

/// The logo's size in the header: at most [maxW] x [maxH], keeping its
/// shape. Units are whatever [maxW]/[maxH] are in.
(int, int) _logoBox(Uint8List png, int maxW, int maxH) {
  final (w, h) = pngSize(png) ?? (1, 1);
  final scale = [maxW / w, maxH / h].reduce((a, b) => a < b ? a : b);
  return ((w * scale).round(), (h * scale).round());
}

sealed class ReportBlock {}

/// A line of text.
class ReportText extends ReportBlock {
  ReportText(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.center = false,
    this.size = 10,
    this.spaceBefore = 0,
  });
  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool center;

  /// In points.
  final double size;

  /// Extra space above, in points.
  final double spaceBefore;
}

/// One table cell.
class ReportCell {
  const ReportCell(
    this.text, {
    this.bold = false,
    this.underline = false,
    this.align = CellAlign.center,
    this.fill,
    this.border = true,
  });
  final String text;
  final bool bold;
  final bool underline;
  final CellAlign align;

  /// A background colour like 'FFFF00' (yellow), or null.
  final String? fill;

  /// False for a cell with no lines around it (a gap between two tables
  /// set side by side).
  final bool border;
}

enum CellAlign { left, center, right }

/// A table: header cells, then rows. [widths] are the share of the table
/// width each column gets (any numbers; they are scaled). [widthPercent]
/// is how much of the page width the table takes.
class ReportTable extends ReportBlock {
  ReportTable({
    required this.header,
    required this.rows,
    required this.widths,
    this.widthPercent = 100,
  });
  final List<ReportCell> header;
  final List<List<ReportCell>> rows;
  final List<num> widths;
  final double widthPercent;
}

/// Starts the next block on a new page.
class ReportPageBreak extends ReportBlock {}

const _medalFills = {1: 'F2BE22', 2: 'C0C7D0', 3: 'CD7F32'};

/// The printed medal colour of a [place] (gold, silver, bronze; the same
/// shades as BrandColors.medal), or null from 4th on.
String? medalFill(int place) => _medalFills[place];

// ---------------------------------------------------------------------
// Printable page (PDF)
// ---------------------------------------------------------------------

String _htmlHeader(ReportDoc doc) {
  String img(Uint8List? png) => png == null
      ? ''
      : '<img alt="" src="data:image/png;base64,${base64Encode(png)}">';
  final b = StringBuffer(
    '<div class="hdr"><div class="logo">${img(doc.schoolLogo)}</div>'
    '<div class="mid">',
  );
  for (final l in doc.headerLines) {
    b.write('<div>${htmlEscape(l)}</div>');
  }
  b.write('</div><div class="logo right">${img(doc.logo)}</div></div>');
  return b.toString();
}

/// The report as a web page made for printing. The browser's print window
/// can save it as a PDF.
String reportToHtml(ReportDoc doc) {
  final b = StringBuffer()
    ..write('<!doctype html><html><head><meta charset="utf-8">')
    ..write('<title>${htmlEscape(doc.title)}</title><style>')
    ..write('@page{size:letter;margin:14mm 16mm}')
    ..write(
      'body{font-family:Arial,Helvetica,sans-serif;color:#000;margin:0;'
      'font-size:10pt;-webkit-print-color-adjust:exact;print-color-adjust:exact}',
    )
    ..write(
      '.hdr{display:flex;align-items:center;justify-content:space-between;'
      'margin-bottom:18px}.hdr .logo{width:90px}'
      '.hdr .logo img{max-width:90px;max-height:72px;display:block}'
      '.hdr .logo.right img{margin-left:auto}',
    )
    ..write('.hdr .mid{text-align:center;font-size:9pt;line-height:2}')
    ..write('.page{page-break-before:always}')
    ..write('p{margin:0 0 6px}')
    ..write(
      'table{border-collapse:collapse;margin:0 0 6px;page-break-inside:auto}',
    )
    ..write('tr{page-break-inside:avoid}')
    ..write(
      'td,th{border:2px solid #000;padding:3px 5px;font-size:9pt;'
      'vertical-align:middle}',
    )
    ..write('td.nb,th.nb{border:none}')
    ..write('th{font-weight:bold;text-decoration:underline}')
    ..write('</style></head><body>')
    ..write(_htmlHeader(doc));
  for (final block in doc.blocks) {
    switch (block) {
      case ReportPageBreak():
        b.write('<div class="page"></div>${_htmlHeader(doc)}');
      case ReportText():
        final style = [
          'font-size:${block.size}pt',
          if (block.bold) 'font-weight:bold',
          if (block.italic) 'font-style:italic',
          if (block.underline) 'text-decoration:underline',
          if (block.center) 'text-align:center',
          if (block.spaceBefore > 0) 'margin-top:${block.spaceBefore}pt',
        ].join(';');
        b.write(
          '<p style="$style">${block.text.isEmpty ? '&nbsp;' : htmlEscape(block.text)}</p>',
        );
      case ReportTable():
        final total = block.widths.fold<num>(0, (a, w) => a + w);
        b.write('<table style="width:${block.widthPercent}%"><colgroup>');
        for (final w in block.widths) {
          b.write(
            '<col style="width:${(w * 100 / total).toStringAsFixed(1)}%">',
          );
        }
        b.write('</colgroup><thead><tr>');
        for (final c in block.header) {
          b.write(_htmlCell('th', c));
        }
        b.write('</tr></thead><tbody>');
        for (final row in block.rows) {
          b.write('<tr>');
          for (final c in row) {
            b.write(_htmlCell('td', c));
          }
          b.write('</tr>');
        }
        b.write('</tbody></table>');
    }
  }
  b.write('</body></html>');
  return b.toString();
}

String _htmlCell(String tag, ReportCell c) {
  final style = [
    'text-align:${c.align.name}',
    if (c.bold) 'font-weight:bold',
    // An empty cell would show a lone underscore.
    if (c.text.isEmpty) 'text-decoration:none',
    if (c.underline && c.text.isNotEmpty) 'text-decoration:underline',
    if (c.fill != null) 'background:#${c.fill}',
  ].join(';');
  final cls = c.border ? '' : ' class="nb"';
  final text = c.text.isEmpty ? '&nbsp;' : htmlEscape(c.text);
  return '<$tag$cls style="$style">$text</$tag>';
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

String _run(
  String text, {
  bool bold = false,
  bool italic = false,
  bool underline = false,
  double? size,
}) {
  final props = [
    if (bold) '<w:b/>',
    if (italic) '<w:i/>',
    if (underline) '<w:u w:val="single"/>',
    if (size != null)
      '<w:sz w:val="${(size * 2).round()}"/><w:szCs w:val="${(size * 2).round()}"/>',
  ].join();
  return '<w:r>${props.isEmpty ? '' : '<w:rPr>$props</w:rPr>'}'
      '<w:t xml:space="preserve">${_x(text)}</w:t></w:r>';
}

String _para(
  String text, {
  bool bold = false,
  bool italic = false,
  bool underline = false,
  double? size,
  String? align,
  bool pageBreakBefore = false,
  int before = 0,
  int after = 80,
}) {
  final pPr = [
    if (pageBreakBefore) '<w:pageBreakBefore/>',
    '<w:spacing w:before="$before" w:after="$after"/>',
    if (align != null) '<w:jc w:val="$align"/>',
  ].join();
  return '<w:p><w:pPr>$pPr</w:pPr>'
      '${text.isEmpty ? '' : _run(text, bold: bold, italic: italic, underline: underline, size: size)}</w:p>';
}

String _cellBorders(bool on) {
  const line = 'w:val="single" w:sz="12" w:space="0" w:color="000000"';
  const none = 'w:val="nil"';
  final v = on ? line : none;
  return '<w:tcBorders><w:top $v/><w:left $v/><w:bottom $v/><w:right $v/></w:tcBorders>';
}

String _table(ReportTable t) {
  final tableWidth = (_textWidth * t.widthPercent / 100).round();
  final total = t.widths.fold<num>(0, (a, w) => a + w);
  final widths = [for (final w in t.widths) (w * tableWidth / total).round()];
  final b = StringBuffer()
    ..write('<w:tbl><w:tblPr><w:tblW w:w="$tableWidth" w:type="dxa"/>')
    ..write('<w:tblLayout w:type="fixed"/>')
    ..write(
      '<w:tblCellMar><w:top w:w="40" w:type="dxa"/><w:left w:w="70" w:type="dxa"/>'
      '<w:bottom w:w="40" w:type="dxa"/><w:right w:w="70" w:type="dxa"/></w:tblCellMar>',
    )
    ..write('</w:tblPr><w:tblGrid>');
  for (final w in widths) {
    b.write('<w:gridCol w:w="$w"/>');
  }
  b.write('</w:tblGrid>');

  void row(List<ReportCell> cells, {bool header = false}) {
    b.write(
      header
          ? '<w:tr><w:trPr><w:tblHeader/><w:cantSplit/></w:trPr>'
          : '<w:tr><w:trPr><w:cantSplit/></w:trPr>',
    );
    for (var c = 0; c < widths.length; c++) {
      final cell = c < cells.length ? cells[c] : const ReportCell('');
      b.write(
        '<w:tc><w:tcPr><w:tcW w:w="${widths[c]}" w:type="dxa"/>'
        '${_cellBorders(cell.border)}'
        '${cell.fill == null ? '' : '<w:shd w:val="clear" w:color="auto" w:fill="${cell.fill}"/>'}'
        '<w:vAlign w:val="center"/></w:tcPr>',
      );
      b.write(
        _para(
          cell.text,
          bold: header || cell.bold,
          underline: header || cell.underline,
          size: 9,
          after: 0,
          align: switch (cell.align) {
            CellAlign.left => 'left',
            CellAlign.center => 'center',
            CellAlign.right => 'right',
          },
        ),
      );
      b.write('</w:tc>');
    }
    b.write('</w:tr>');
  }

  row(t.header, header: true);
  for (final r in t.rows) {
    row(r);
  }
  b.write('</w:tbl>');
  return b.toString();
}

String _documentXml(ReportDoc doc) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<w:document $_wNs><w:body>');
  var breakNext = false;
  for (final block in doc.blocks) {
    switch (block) {
      case ReportPageBreak():
        breakNext = true;
        continue;
      case ReportText():
        b.write(
          _para(
            block.text,
            bold: block.bold,
            italic: block.italic,
            underline: block.underline,
            size: block.size,
            align: block.center ? 'center' : null,
            before: (block.spaceBefore * 20).round(),
            pageBreakBefore: breakNext,
          ),
        );
      case ReportTable():
        if (breakNext) b.write(_para('', pageBreakBefore: true, after: 0));
        b.write(_table(block));
        // Word needs a paragraph after a table; it also gives a gap.
        b.write(_para('', after: 120));
    }
    breakNext = false;
  }
  b
    ..write('<w:sectPr>')
    ..write('<w:headerReference w:type="default" r:id="rIdHeader"/>')
    ..write('<w:pgSz w:w="12240" w:h="15840"/>')
    ..write(
      '<w:pgMar w:top="2300" w:right="1080" w:bottom="1080" w:left="1080" '
      'w:header="500" w:footer="500" w:gutter="0"/>',
    )
    ..write('</w:sectPr></w:body></w:document>');
  return b.toString();
}

/// The page header: school logo, the header lines, club logo. A table
/// with no lines, so a logo dropped in either side cell stays there.
String _headerXml(ReportDoc doc) {
  const side = 2200;
  const mid = _textWidth - 2 * side;
  String cell(int w, String content) =>
      '<w:tc><w:tcPr><w:tcW w:w="$w" w:type="dxa"/>${_cellBorders(false)}'
      '<w:vAlign w:val="center"/></w:tcPr>$content</w:tc>';
  final lines = doc.headerLines.isEmpty
      ? _para('', after: 0)
      : doc.headerLines
            .map((l) => _para(l, size: 9, align: 'center', after: 120))
            .join();
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:hdr $_wNs $_drawingNs>'
      '<w:tbl><w:tblPr><w:tblW w:w="$_textWidth" w:type="dxa"/>'
      '<w:tblLayout w:type="fixed"/></w:tblPr>'
      '<w:tblGrid><w:gridCol w:w="$side"/><w:gridCol w:w="$mid"/>'
      '<w:gridCol w:w="$side"/></w:tblGrid>'
      '<w:tr><w:trPr><w:trHeight w:val="1300"/></w:trPr>'
      '${cell(side, doc.schoolLogo == null ? _para('', align: 'left', after: 0) : _logoPara(doc.schoolLogo!, _schoolLogoId))}'
      '${cell(mid, lines)}'
      '${cell(side, doc.logo == null ? _para('', align: 'right', after: 0) : _logoPara(doc.logo!, _clubLogoId))}'
      '</w:tr></w:tbl>'
      '${_para('', after: 0)}'
      '</w:hdr>';
}

const _stylesXml =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
    '<w:docDefaults><w:rPrDefault><w:rPr>'
    '<w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:eastAsia="Arial" w:cs="Arial"/>'
    '<w:color w:val="000000"/><w:sz w:val="20"/><w:szCs w:val="20"/>'
    '<w:lang w:val="en-PH"/></w:rPr></w:rPrDefault>'
    '<w:pPrDefault><w:pPr><w:spacing w:after="80" w:line="240" w:lineRule="auto"/>'
    '</w:pPr></w:pPrDefault></w:docDefaults>'
    '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
    '</w:styles>';

const _contentTypes =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Default Extension="png" ContentType="image/png"/>'
    '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
    '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
    '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>'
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
    '</Relationships>';

String _coreXml(ReportDoc doc) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
    'xmlns:dc="http://purl.org/dc/elements/1.1/">'
    '<dc:title>${_x(doc.title)}</dc:title>'
    '<dc:creator>SwimHQ</dc:creator>'
    '</cp:coreProperties>';

const _drawingNs =
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"';

/// The two header pictures: (Word id, relationship id, file, name, side).
const _schoolLogoId = (
  1,
  'rIdSchoolLogo',
  'school_logo.png',
  'School logo',
  'left',
);
const _clubLogoId = (2, 'rIdLogo', 'logo.png', 'Club logo', 'right');

/// A logo picture inside one of the header's side cells. Word measures
/// pictures in EMUs: 914400 to an inch.
String _logoPara(Uint8List png, (int, String, String, String, String) which) {
  final (id, rel, file, name, align) = which;
  const inch = 914400;
  final (cx, cy) = _logoBox(png, inch * 11 ~/ 10, inch * 8 ~/ 10);
  return '<w:p><w:pPr><w:spacing w:before="0" w:after="0"/><w:jc w:val="$align"/></w:pPr>'
      '<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
      '<wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$id" name="$name"/>'
      '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<pic:pic><pic:nvPicPr><pic:cNvPr id="$id" name="$file"/><pic:cNvPicPr/></pic:nvPicPr>'
      '<pic:blipFill><a:blip r:embed="$rel"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
      '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
      '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';
}

String _headerRels(ReportDoc doc) {
  String rel((int, String, String, String, String) which) =>
      '<Relationship Id="${which.$2}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/${which.$3}"/>';
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${doc.schoolLogo == null ? '' : rel(_schoolLogoId)}'
      '${doc.logo == null ? '' : rel(_clubLogoId)}'
      '</Relationships>';
}

/// The report as a Word file (.docx), ready to download.
Uint8List reportToDocx(ReportDoc doc) => makeZip({
  '[Content_Types].xml': _contentTypes,
  if (doc.logo != null || doc.schoolLogo != null)
    'word/_rels/header1.xml.rels': _headerRels(doc),
  if (doc.schoolLogo != null) 'word/media/school_logo.png': doc.schoolLogo!,
  if (doc.logo != null) 'word/media/logo.png': doc.logo!,
  '_rels/.rels': _rootRels,
  'word/document.xml': _documentXml(doc),
  'word/_rels/document.xml.rels': _documentRels,
  'word/styles.xml': _stylesXml,
  'word/header1.xml': _headerXml(doc),
  'docProps/core.xml': _coreXml(doc),
});

/// The MIME type of a .docx file.
const docxMimeType =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
