import 'dart:typed_data';

/// Not on the web (phones, tests): picking pictures isn't built there yet.
bool get canPickImages => false;

Future<Uint8List?> pickImageBytes() async => null;
