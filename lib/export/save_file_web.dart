import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

bool get canExport => true;

/// Downloads [text] as a file called [fileName].
Future<void> saveTextFile(String fileName, String text, String mimeType) async {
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
Future<void> saveBytesFile(
  String fileName,
  Uint8List bytes,
  String mimeType,
) async {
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
/// gives a PDF.
///
/// On computers a hidden frame is printed, so pop-up blockers don't stop it.
/// Phones (iPhone Safari, Android Chrome) can't print a hidden frame, so
/// there the page opens in a new tab with a "Save as PDF" button on top.
Future<void> printHtml(String html) async {
  if (_isPhoneOrTablet) {
    _openPrintTab(html);
    return;
  }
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

bool get _isPhoneOrTablet {
  final nav = web.window.navigator;
  final ua = nav.userAgent;
  if (RegExp('iPhone|iPad|iPod|Android|Mobile').hasMatch(ua)) return true;
  // iPads say "Macintosh" but have a touch screen.
  return ua.contains('Macintosh') && nav.maxTouchPoints > 1;
}

/// The bar on top of the page in the phone tab. It is hidden when
/// printing, so it is not in the PDF.
const _phoneBar =
    '<style>'
    '#swimhq-bar{position:sticky;top:0;z-index:9;background:#0B1220;'
    'color:#fff;padding:10px 12px;'
    'font:15px -apple-system,Roboto,Arial,sans-serif}'
    '#swimhq-bar button{font:inherit;font-weight:600;background:#007BFF;'
    'color:#fff;border:0;border-radius:8px;padding:10px 16px;'
    'margin-right:8px}'
    '#swimhq-bar small{display:block;margin-top:6px;opacity:.85}'
    '@media print{#swimhq-bar{display:none}}'
    '</style>'
    '<div id="swimhq-bar">'
    '<button onclick="window.print()">Save as PDF</button>'
    '<small>iPhone: in the print window tap the Share button, then '
    '"Save to Files". Android: pick "Save as PDF" as the printer.</small>'
    '</div>';

/// Opens [html] in a new tab (phones), with the [_phoneBar] on top.
void _openPrintTab(String html) {
  var page = html;
  if (!page.contains('name="viewport"')) {
    page = page.replaceFirst(
      '<head>',
      '<head><meta name="viewport" '
          'content="width=device-width, initial-scale=1">',
    );
  }
  page = page.contains('<body>')
      ? page.replaceFirst('<body>', '<body>$_phoneBar')
      : '$_phoneBar$page';
  final blob = web.Blob(
    [page.toJS].toJS,
    web.BlobPropertyBag(type: 'text/html;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..target = '_blank';
  web.document.body!.append(a);
  a.click();
  a.remove();
  // Keep the page alive long enough for the new tab to load it.
  Future<void>.delayed(
    const Duration(minutes: 5),
    () => web.URL.revokeObjectURL(url),
  );
}
