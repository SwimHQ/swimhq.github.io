/// The printable poster for a club join link: the club's name, a big QR
/// code and the link written out. Kept free of Flutter so it can be
/// tested on its own.
library;

import 'package:qr/qr.dart';

import '../export/export.dart' show htmlEscape;

/// [data] (a link) as a QR code drawn in SVG, [size] pixels square,
/// with the 4-square white border QR readers expect.
String qrSvg(String data, {int size = 360}) {
  final image = QrImage(
    QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M),
  );
  final n = image.moduleCount;
  const quiet = 4;
  final total = n + quiet * 2;
  final path = StringBuffer();
  for (var row = 0; row < n; row++) {
    for (var col = 0; col < n; col++) {
      if (image.isDark(row, col)) {
        path.write('M${col + quiet} ${row + quiet}h1v1h-1z');
      }
    }
  }
  return '<svg xmlns="http://www.w3.org/2000/svg" width="$size" '
      'height="$size" viewBox="0 0 $total $total" shape-rendering="crispEdges">'
      '<rect width="$total" height="$total" fill="#fff"/>'
      '<path fill="#000" d="$path"/></svg>';
}

/// A one-page poster to print or save as PDF.
String joinPosterHtml({
  required String clubName,
  required String url,
  required String audience,
}) {
  final club = htmlEscape(clubName);
  return '<!doctype html><html><head><meta charset="utf-8">'
      '<title>Join $club on SwimHQ</title><style>'
      '@page{size:A4;margin:16mm}'
      'body{font-family:Arial,sans-serif;color:#0B1220;text-align:center;margin:0}'
      'h1{font-size:34px;margin:24px 0 8px}'
      'h2{font-size:22px;font-weight:normal;margin:0 0 28px;color:#333}'
      '.qr{margin:0 auto 24px}'
      'ol{display:inline-block;text-align:left;font-size:18px;line-height:1.7;margin:0 0 24px}'
      '.url{font-family:monospace;font-size:16px;word-break:break-all;color:#007BFF}'
      '.foot{margin-top:28px;font-size:13px;color:#666}'
      '</style></head><body>'
      '<h1>Join $club</h1>'
      '<h2>${htmlEscape(audience)}: scan to join us on SwimHQ</h2>'
      '<div class="qr">${qrSvg(url)}</div>'
      '<ol><li>Open your phone camera and point it at the code.</li>'
      '<li>Tap the link and create your SwimHQ account.</li>'
      '<li>Choose who you are. A coach approves your request.</li></ol>'
      '<div class="url">${htmlEscape(url)}</div>'
      '<div class="foot">SwimHQ</div>'
      '</body></html>';
}
