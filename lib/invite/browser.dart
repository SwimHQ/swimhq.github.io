import 'browser_stub.dart'
    if (dart.library.js_interop) 'browser_web.dart'
    as impl;

/// Takes `?invite=...` (or `?join=...`) out of the address bar, so refreshing the page
/// doesn't offer the same invite again. Does nothing outside a browser.
void clearInviteFromAddressBar() => impl.clearInviteFromAddressBar();

/// Opens the phone's share sheet (Messenger, Viber, email...) with
/// [text]. Returns false when this browser has no share sheet, or the
/// person closed it, so the caller can copy the text instead.
Future<bool> shareText(String text) => impl.shareText(text);
