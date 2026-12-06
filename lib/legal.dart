import 'package:url_launcher/url_launcher.dart';

/// Swimmers younger than this get their own login only through a parent
/// (the database checks it too: own_login_age() in migration 76).
const ownLoginAge = 13;

/// Saved with each new account, to show which policy was agreed to.
/// Change it when web/privacy.html changes in an important way.
const privacyPolicyVersion = '2026-12-06';

/// The public privacy policy page (web/privacy.html).
final privacyPolicyUrl = Uri.parse('https://swimhq.github.io/privacy.html');

/// The public "how to delete your account" page (web/delete-account.html),
/// also the link Google Play asks for.
final deleteAccountUrl = Uri.parse(
  'https://swimhq.github.io/delete-account.html',
);

/// Opens one of the pages above in a new tab or the phone's browser.
Future<void> openLegalPage(Uri url) async {
  try {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Nothing more to do if no browser opens.
  }
}
