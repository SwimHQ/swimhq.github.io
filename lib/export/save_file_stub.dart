import 'dart:typed_data';

/// Not on the web: saving and printing are not available.
bool get canExport => false;

void saveTextFile(String fileName, String text, String mimeType) {
  throw UnsupportedError('Saving files works in the web app only.');
}

void saveBytesFile(String fileName, Uint8List bytes, String mimeType) {
  throw UnsupportedError('Saving files works in the web app only.');
}

void printHtml(String html) {
  throw UnsupportedError('Printing works in the web app only.');
}
