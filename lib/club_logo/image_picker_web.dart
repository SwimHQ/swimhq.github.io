import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../export/report_doc.dart' show docxMimeType;
import '../training_plan_excel.dart' show xlsxMimeType;

bool get canPickImages => true;

/// Opens the browser's file picker for a JPG or PNG picture and returns
/// its bytes, or null when nothing was picked.
Future<Uint8List?> pickImageBytes() async =>
    (await _pick('image/jpeg,image/png,.jpg,.jpeg,.png'))?.bytes;

/// The same for a Word file (.docx).
Future<({String name, Uint8List bytes})?> pickWordFile() =>
    _pick('$docxMimeType,.docx');

/// The same for an Excel file (.xlsx).
Future<({String name, Uint8List bytes})?> pickExcelFile() =>
    _pick('$xlsxMimeType,.xlsx');

Future<({String name, Uint8List bytes})?> _pick(String accept) {
  final result = Completer<({String name, Uint8List bytes})?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept;
  input.style.display = 'none';

  void finish(web.File? file) {
    if (result.isCompleted) return;
    input.remove();
    if (file == null) {
      result.complete(null);
      return;
    }
    file.arrayBuffer().toDart.then(
      (buffer) => result.complete((
        name: file.name,
        bytes: buffer.toDart.asUint8List(),
      )),
      onError: (Object e) => result.completeError(e),
    );
  }

  input.addEventListener(
    'change',
    ((web.Event _) {
      final files = input.files;
      finish(files != null && files.length > 0 ? files.item(0) : null);
    }).toJS,
  );
  input.addEventListener('cancel', ((web.Event _) => finish(null)).toJS);
  web.document.body?.append(input);
  input.click();
  return result.future;
}
