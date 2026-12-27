import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Swimmers younger than this get their own login only through a parent
/// (the database checks it too: own_login_age() in migration 76).
const ownLoginAge = 13;

/// Saved with each new account, to show which policy was agreed to.
/// Change it when web/privacy.html changes in an important way.
const privacyPolicyVersion = '2026-12-27';

/// Saved with each account that accepts web/terms.html. Change it when the
/// terms change in an important way; everyone is then asked again.
const termsVersion = '2026-12-27';

/// The words next to the tick box on sign-up and [AcceptTermsScreen]. In
/// the Philippines someone under 18 can't agree to a contract alone, so
/// their parent or guardian has to.
const agreeToLegalText =
    'I agree to the terms of use and privacy policy. I am 18 or older, or '
    'my parent or guardian has read them and agrees.';

/// Ticked by a coach before adding a swimmer.
const coachConsentText =
    'A parent or guardian agreed to the club keeping this in SwimHQ (or '
    'the swimmer did, if 18 or older).';

/// Ticked by a parent ([swimmer] false) or swimmer before asking to be
/// linked, which sends the swimmer's name and birthday.
String linkConsentText({required bool swimmer}) => swimmer
    ? 'This is me. I am 18 or older, or my parent or guardian agrees to '
          'the club keeping my training records in SwimHQ.'
    : 'I am this swimmer\'s parent or guardian, and I agree to the club '
          'keeping their training records in SwimHQ.';

/// Ticked once by a parent for each linked child (ParentConsentScreen).
String childConsentText({required String name, required String club}) =>
    'I am $name\'s parent or guardian, and I agree to $club keeping their '
    'training records in SwimHQ.';

/// Where people can write to SwimHQ (also in the privacy policy).
const contactEmail = 'swimhq.projectz@gmail.com';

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
const clubTermsVersion = '2026-12-27';

/// The public privacy policy page (web/privacy.html).
final privacyPolicyUrl = Uri.parse('https://swimhq.github.io/privacy.html');

/// The terms of use (web/terms.html).
final termsUrl = Uri.parse('https://swimhq.github.io/terms.html');

/// The cookie policy (web/cookies.html).
final cookiePolicyUrl = Uri.parse('https://swimhq.github.io/cookies.html');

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
/// for a club or school.
Future<void> recordClubTermsAccepted() => _record({
  'club_terms_accepted_at': DateTime.now().toUtc().toIso8601String(),
  'club_terms_version': clubTermsVersion,
});

/// Notes on the signed-in account that a parent (or swimmer) ticked
/// [linkConsentText], and under which privacy policy. For a parent it is
/// also saved for that child, so [agreeForChildren] isn't needed later.
/// Wait for this before looking for children who still need a yes.
Future<void> recordLinkConsent() async {
  try {
    await Supabase.instance.client.rpc(
      'agree_on_link_request',
      params: {'p_version': privacyPolicyVersion},
    );
  } catch (_) {
    // Not saved: the parent is simply asked once more after linking.
  }
  await _record({
    'link_consent_at': DateTime.now().toUtc().toIso8601String(),
    'link_consent_version': privacyPolicyVersion,
  });
}

/// Saves that the signed-in parent agreed ([childConsentText]) for these
/// children. Throws when it couldn't be saved.
Future<void> agreeForChildren(List<String> swimmerIds) =>
    Supabase.instance.client.rpc(
      'agree_for_children',
      params: {'p_swimmer_ids': swimmerIds, 'p_version': privacyPolicyVersion},
    );

/// Best effort: what the person was doing still works if this fails.
Future<void> _record(Map<String, dynamic> data) async {
  try {
    await Supabase.instance.client.auth.updateUser(UserAttributes(data: data));
  } catch (_) {
    // This is only a record.
  }
}

/// Adds the font and PDF reader to the "Open-source licences" page.
/// Flutter lists every Dart package there by itself.
void registerExtraLicences() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Inter (font)',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    yield const LicenseEntryWithLineBreaks(
      ['pdf.js'],
      'Copyright Mozilla Foundation and contributors.\n\n'
      'Licensed under the Apache License, Version 2.0. The full text is at '
      'https://swimhq.github.io/pdfjs/LICENSE',
    );
  });
}
