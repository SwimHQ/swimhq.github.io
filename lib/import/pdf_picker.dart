import 'pdf_picker_stub.dart'
    if (dart.library.js_interop) 'pdf_picker_web.dart'
    as impl;

/// A results PDF the coach picked, as text (see web/pdf_text.js).
class PickedPdf {
  PickedPdf(this.fileName, this.text);
  final String fileName;
  final String text;
}

/// True where PDFs can be read (the web app for now).
bool get canReadPdfs => impl.canReadPdfs;

/// Opens the file picker and reads the PDF's text. Null when the coach
/// picked nothing.
Future<PickedPdf?> pickPdfText() async {
  final picked = await impl.pickPdf();
  return picked == null ? null : PickedPdf(picked.$1, picked.$2);
}
