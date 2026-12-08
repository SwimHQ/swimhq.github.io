import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Swimmers younger than this get their own login only through a parent
/// (the database checks it too: own_login_age() in migration 76).
const ownLoginAge = 13;

/// Saved with each new account, to show which policy was agreed to.
/// Change it when web/privacy.html changes in an important way.
const privacyPolicyVersion = '2026-12-08b';

/// Saved with each account that accepts web/terms.html. Change it when the
/// terms change in an important way; everyone is then asked again.
const termsVersion = '2026-12-08';

/// True when [metadata] (the signed-in user's metadata) does not show the
/// current privacy policy and terms as accepted.
bool needsToAcceptLegal(Map<String, dynamic>? metadata) =>
    metadata?['privacy_version'] != privacyPolicyVersion ||
    metadata?['terms_version'] != termsVersion;

/// User metadata that records agreeing to the current policy and terms now.
Map<String, dynamic> legalAcceptance() {
  final now = DateTime.now().toUtc().toIso8601String();
  return {
    'privacy_accepted_at': now,
    'privacy_version': privacyPolicyVersion,
    'terms_accepted_at': now,
    'terms_version': termsVersion,
  };
}

/// Saved when someone registers a club or school, to show which version of
/// web/club-data-terms.html the club accepted.
const clubTermsVersion = '2026-12-08';

/// The public privacy policy page (web/privacy.html).
final privacyPolicyUrl = Uri.parse('https://swimhq.github.io/privacy.html');

/// The terms of use (web/terms.html).
final termsUrl = Uri.parse('https://swimhq.github.io/terms.html');

/// The club data processing terms clubs accept (web/club-data-terms.html).
final clubDataTermsUrl = Uri.parse(
  'https://swimhq.github.io/club-data-terms.html',
);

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

/// Notes on the signed-in account when and which club data terms it accepted
/// for a club or school. Best effort: registering still works if this fails.
Future<void> recordClubTermsAccepted() async {
  try {
    await Supabase.instance.client.auth.updateUser(
      UserAttributes(
        data: {
          'club_terms_accepted_at': DateTime.now().toUtc().toIso8601String(),
          'club_terms_version': clubTermsVersion,
        },
      ),
    );
  } catch (_) {
    // The register step is what matters; this is only a record.
  }
}
