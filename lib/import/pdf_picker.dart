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
