import 'dart:typed_data';

import 'pdf_picker_io.dart'
    if (dart.library.js_interop) 'pdf_picker_web.dart'
    as impl;

/// A results PDF the coach picked, as text (see web/pdf_text.js).
class PickedPdf {
  PickedPdf(this.fileName, this.text);
  final String fileName;
  final String text;
}

/// True where PDFs can be read (the web app and the phone app).
bool get canReadPdfs => impl.canReadPdfs;

/// Opens the file picker and reads the PDF's text. Null when the coach
/// picked nothing.
Future<PickedPdf?> pickPdfText() async {
  final picked = await impl.pickPdf();
  return picked == null ? null : PickedPdf(picked.$1, picked.$2);
}

/// A PDF the coach picked, as positioned text pieces (for grids such as
/// attendance sheets). [pagesJson] is a JSON list of pages, each a list of
/// [text, x, y, width] with y counting up from the bottom of the page.
class PickedPdfWords {
  PickedPdfWords(this.fileName, this.pagesJson);
  final String fileName;
  final String pagesJson;
}

/// Opens the file picker and reads where each piece of text sits. Null
/// when the coach picked nothing.
Future<PickedPdfWords?> pickPdfWords() async {
  final picked = await impl.pickPdfWords();
  return picked == null ? null : PickedPdfWords(picked.$1, picked.$2);
}

/// A file for a meet (a meet program or timeline): the whole file, and for
/// a PDF its positioned words like [PickedPdfWords.pagesJson] ('' for a
/// picture).
class PickedMeetFile {
  PickedMeetFile(this.fileName, this.mimeType, this.bytes, this.pagesJson);
  final String fileName;
  final String mimeType;
  final Uint8List bytes;
  final String pagesJson;

  bool get isPdf => mimeType == 'application/pdf';
}

/// Opens the file picker for a PDF, PNG or JPG. Null when the coach
/// picked nothing.
Future<PickedMeetFile?> pickMeetFile() async {
  final p = await impl.pickMeetFile();
  return p == null ? null : PickedMeetFile(p.$1, p.$2, p.$3, p.$4);
}
