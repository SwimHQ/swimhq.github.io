import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// The phone app: the phone's own picker for a JPG or PNG picture.
bool get canPickImages => true;

Future<Uint8List?> pickImageBytes() async =>
    (await _pick(const ['jpg', 'jpeg', 'png']))?.bytes;

/// The same for a Word file (.docx).
Future<({String name, Uint8List bytes})?> pickWordFile() =>
    _pick(const ['docx']);

/// The same for an Excel file (.xlsx).
Future<({String name, Uint8List bytes})?> pickExcelFile() =>
    _pick(const ['xlsx']);

Future<({String name, Uint8List bytes})?> _pick(List<String> endings) async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: endings,
  );
  return file == null
      ? null
      : (name: file.name, bytes: await file.readAsBytes());
}
