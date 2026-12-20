import 'dart:js_interop';
import 'dart:typed_data';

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

@JS('swimbasePickMeetFile')
external JSPromise<_PickedFile?> _pickMeetFile();

extension type _PickedFile._(JSObject _) implements JSObject {
  external String get name;
  external String get type;
  external JSUint8Array get bytes;
  external String get json;
}

Future<(String, String, Uint8List, String)?> pickMeetFile() async {
  final picked = await _pickMeetFile().toDart;
  if (picked == null) return null;
  return (picked.name, picked.type, picked.bytes.toDart, picked.json);
}
