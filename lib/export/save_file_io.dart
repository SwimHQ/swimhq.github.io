import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:printing/printing.dart';

/// The phone app (Android, iPhone): files are saved with the phone's own
/// "Save to" screen (Downloads, Google Drive, Files...), and printing
/// opens the phone's print screen, where "Save as PDF" gives a PDF.
bool get canExport => true;

/// Saves [text] as a file called [fileName].
Future<void> saveTextFile(String fileName, String text, String mimeType) =>
    saveBytesFile(fileName, utf8.encode(text), mimeType.split(';').first);

/// Saves [bytes] (e.g. a Word file) as a file called [fileName].
Future<void> saveBytesFile(
  String fileName,
  Uint8List bytes,
  String mimeType,
) async {
  await FilePicker.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: mimeType,
  );
}

/// Opens the phone's print screen for [html]. "Save as PDF" there gives
/// a PDF.
Future<void> printHtml(String html) async {
  await Printing.layoutPdf(
    name: _title(html) ?? 'SwimHQ',
    // The phone's own web view turns the page into a PDF, the same way
    // the website's print window does.
    // ignore: deprecated_member_use
    onLayout: (format) => Printing.convertHtml(html: html, format: format),
  );
}

String? _title(String html) {
  final m = RegExp(r'<title>([^<]*)</title>').firstMatch(html);
  final t = m?.group(1)?.trim();
  return t == null || t.isEmpty ? null : t;
}
