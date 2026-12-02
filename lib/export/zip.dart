import 'dart:convert';
import 'dart:typed_data';

/// Makes a .zip file holding [files] (path -> text, or path -> bytes
/// for a picture), stored without compression. A Word file (.docx) is a
/// zip of a few XML files, and small reports don't need compressing.
Uint8List makeZip(Map<String, Object> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var count = 0;
  for (final entry in files.entries) {
    final name = utf8.encode(entry.key);
    final value = entry.value;
    final List<int> data = value is String
        ? utf8.encode(value)
        : value as List<int>;
    final crc = crc32(data);
    final offset = out.length;
    // Local file header.
    out.add(_u32(0x04034b50));
    out.add(_u16(20)); // version needed
    out.add(_u16(0x0800)); // names are UTF-8
    out.add(_u16(0)); // stored
    out.add(_u16(0)); // time
    out.add(_u16(0x21)); // date: 1 Jan 1980
    out.add(_u32(crc));
    out.add(_u32(data.length));
    out.add(_u32(data.length));
    out.add(_u16(name.length));
    out.add(_u16(0));
    out.add(name);
    out.add(data);
    // Its entry in the central directory.
    central.add(_u32(0x02014b50));
    central.add(_u16(20)); // made by
    central.add(_u16(20)); // needed
    central.add(_u16(0x0800));
    central.add(_u16(0));
    central.add(_u16(0));
    central.add(_u16(0x21));
    central.add(_u32(crc));
    central.add(_u32(data.length));
    central.add(_u32(data.length));
    central.add(_u16(name.length));
    central.add(_u16(0)); // extra
    central.add(_u16(0)); // comment
    central.add(_u16(0)); // disk
    central.add(_u16(0)); // internal attributes
    central.add(_u32(0)); // external attributes
    central.add(_u32(offset));
    central.add(name);
    count++;
  }
  final centralOffset = out.length;
  final centralBytes = central.takeBytes();
  out.add(centralBytes);
  // End of central directory.
  out.add(_u32(0x06054b50));
  out.add(_u16(0));
  out.add(_u16(0));
  out.add(_u16(count));
  out.add(_u16(count));
  out.add(_u32(centralBytes.length));
  out.add(_u32(centralOffset));
  out.add(_u16(0));
  return out.takeBytes();
}

Uint8List _u16(int v) =>
    (ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List();
Uint8List _u32(int v) =>
    (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List();

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

/// The CRC-32 checksum zip files use.
int crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
