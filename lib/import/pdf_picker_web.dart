import 'dart:js_interop';

/// Defined in web/pdf_text.js.
@JS('swimbasePickPdfText')
external JSPromise<_Picked?> _pickPdfText();

extension type _Picked._(JSObject _) implements JSObject {
  external String get name;
  external String get text;
}

@JS('swimbasePickPdfWords')
external JSPromise<_PickedWords?> _pickPdfWords();

extension type _PickedWords._(JSObject _) implements JSObject {
  external String get name;
  external String get json;
}

bool get canReadPdfs => true;

Future<(String, String)?> pickPdf() async {
  final picked = await _pickPdfText().toDart;
  if (picked == null) return null;
  return (picked.name, picked.text);
}

Future<(String, String)?> pickPdfWords() async {
  final picked = await _pickPdfWords().toDart;
  if (picked == null) return null;
  return (picked.name, picked.json);
}
