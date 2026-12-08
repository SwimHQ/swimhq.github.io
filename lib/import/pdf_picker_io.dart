import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:pdfrx/pdfrx.dart';

import 'pdf_lines.dart';

/// The phone app (Android, iPhone): the coach picks a PDF with the
/// phone's own file picker, and PDFium (the PDF reader inside Chrome)
/// reads its text. The pieces are put into lines the same way the web
/// app does (lib/import/pdf_lines.dart), so the Hy-Tek and attendance
/// readers see the same text on both.
bool get canReadPdfs => true;

Future<(String, String)?> pickPdf() async {
  final picked = await _pick();
  if (picked == null) return null;
  return (picked.$1, textFromPages(await _readPieces(picked.$2)));
}

Future<(String, String)?> pickPdfWords() async {
  final picked = await _pick();
  if (picked == null) return null;
  final pages = await _readPieces(picked.$2);
  return (picked.$1, jsonEncode(wordsFromPages(pages)));
}

Future<(String, Uint8List)?> _pick() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['pdf'],
  );
  if (file == null) return null;
  return (file.name, await file.readAsBytes());
}

/// Every piece of text on every page, top page first.
Future<List<List<PdfTextPiece>>> _readPieces(Uint8List bytes) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openData(bytes);
  try {
    final pages = <List<PdfTextPiece>>[];
    for (final page in doc.pages) {
      final raw = await page.loadText();
      if (raw == null) {
        pages.add(const []);
        continue;
      }
      final text = raw.fullText;
      final chars = <PdfChar>[
        for (var i = 0; i < text.length && i < raw.charRects.length; i++)
          PdfChar(
            text[i],
            raw.charRects[i].left,
            raw.charRects[i].top,
            raw.charRects[i].right,
            raw.charRects[i].bottom,
          ),
      ];
      pages.add(piecesFromChars(chars));
    }
    return pages;
  } finally {
    await doc.dispose();
  }
}
