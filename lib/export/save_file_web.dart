import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

bool get canExport => true;

/// Downloads [text] as a file called [fileName].
void saveTextFile(String fileName, String text, String mimeType) {
  final blob = web.Blob([text.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName;
  web.document.body!.append(a);
  a.click();
  a.remove();
  web.URL.revokeObjectURL(url);
}

/// Downloads [bytes] (e.g. a Word file) as a file called [fileName].
void saveBytesFile(String fileName, Uint8List bytes, String mimeType) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName;
  web.document.body!.append(a);
  a.click();
  a.remove();
  // Give the browser a moment to start the download first.
  Future<void>.delayed(
    const Duration(seconds: 30),
    () => web.URL.revokeObjectURL(url),
  );
}

/// Opens the browser's print window for [html]. "Save as PDF" there
/// gives a PDF. Uses a hidden frame so pop-up blockers don't stop it.
void printHtml(String html) {
  final frame = web.HTMLIFrameElement()
    ..style.position = 'fixed'
    ..style.width = '0'
    ..style.height = '0'
    ..style.border = '0';
  web.document.body!.append(frame);
  frame.srcdoc = html.toJS;
  frame.onload = ((web.Event _) {
    frame.contentWindow?.print();
    // Leave the frame a minute so the print window can read it.
    Future<void>.delayed(const Duration(minutes: 1), () => frame.remove());
  }).toJS;
}
