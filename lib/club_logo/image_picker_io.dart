import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// The phone app: the phone's own picker for a JPG or PNG picture.
bool get canPickImages => true;

Future<Uint8List?> pickImageBytes() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['jpg', 'jpeg', 'png'],
  );
  return file?.readAsBytes();
}
