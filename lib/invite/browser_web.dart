import 'dart:js_interop';

import 'package:web/web.dart' as web;

void clearInviteFromAddressBar() {
  try {
    final location = web.window.location;
    if (!location.search.contains('invite=')) return;
    web.window.history.replaceState(
      null,
      '',
      '${location.pathname}${location.hash}',
    );
  } catch (_) {
    // Not important if it fails.
  }
}

Future<bool> shareText(String text) async {
  try {
    final navigator = web.window.navigator;
    final data = web.ShareData(text: text);
    if (!navigator.canShare(data)) return false;
    await navigator.share(data).toDart;
    return true;
  } catch (_) {
    // No share sheet here (most computers), or it was closed.
    return false;
  }
}
