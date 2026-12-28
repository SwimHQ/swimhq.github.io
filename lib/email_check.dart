import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'password_reset.dart' show appAddress, linkBase;

/// Signing in before confirming your email.
///
/// Supabase's own "Confirm email" switch is off, so people can sign in
/// straight after signing up. SwimHQ keeps its own record of who has
/// tapped the link in their email (profiles.email_verified_at, see the
/// email_verified.sql update). Until then:
///   * parents get a limited home ([EmailGate.limitedParent]): they can
///     link their child and see each child's summary card, nothing more;
///   * coaches and swimmers only see a "Confirm your email" screen
///     ([EmailGate.blocked]).
enum EmailGate {
  /// Confirmed: everything is open.
  open,

  /// A parent who hasn't confirmed yet.
  limitedParent,

  /// A coach or swimmer who hasn't confirmed yet.
  blocked,
}

/// What someone sees, from whether they confirmed their email and the
/// account type they picked at sign-up ('coach', 'parent', 'swimmer').
EmailGate emailGate({required bool verified, required String? accountType}) {
  if (verified) return EmailGate.open;
  return accountType == 'parent' ? EmailGate.limitedParent : EmailGate.blocked;
}

/// The one-time code from a "confirm your email" link
/// (`?token_hash=...&type=email`), or null when the app was opened
/// without one. Password reset links (type=recovery) are left alone.
String? confirmEmailToken(Uri uri) {
  final params = <String, String>{...uri.queryParameters};
  final fragment = uri.fragment.startsWith('/')
      ? uri.fragment.substring(1)
      : uri.fragment;
  if (fragment.contains('=')) {
    try {
      params.addAll(Uri.splitQueryString(fragment));
    } catch (_) {
      // Not a list of settings; ignore it.
    }
  }
  final hash = params['token_hash'];
  final type = params['type'];
  if (hash == null || hash.isEmpty) return null;
  return type == 'email' || type == 'magiclink' ? hash : null;
}

/// Talks to Supabase about email confirmation.
class EmailCheck {
  EmailCheck._();

  /// Goes up by one whenever someone confirmed their email in this app
  /// (for example by opening the link), so screens can check again.
  static final changed = ValueNotifier<int>(0);

  /// The address a confirmation link was just sent to at sign-up.
  static String? justSentTo;

  static GoTrueClient get _auth => Supabase.instance.client.auth;

  /// True when the signed-in person has confirmed their email. Also true
  /// when the database update isn't run yet, so nobody gets locked out.
  static Future<bool> isVerified() async {
    if (_auth.currentUser == null) return false;
    try {
      return await Supabase.instance.client.rpc('my_email_verified') != false;
    } catch (_) {
      // The update isn't on the database yet, or no connection.
      return true;
    }
  }

  /// Emails a "confirm your email" link to [email]. It uses Supabase's
  /// "Magic link" email (supabase/email-templates/magic-link.html).
  static Future<void> sendLink(String email) => _auth.signInWithOtp(
    email: email,
    shouldCreateUser: false,
    emailRedirectTo: appAddress(linkBase()),
  );

  /// Uses the code from a confirmation link: signs in with it, which marks
  /// the email confirmed. Throws when the link expired or was used.
  static Future<void> useLink(String tokenHash) async {
    await _auth.verifyOTP(type: OtpType.email, tokenHash: tokenHash);
    await isVerified();
    changed.value++;
  }
}

/// The "Confirm your email" card: where the link went, a button to send
/// it again, and "I've confirmed" to check again.
class ConfirmEmailCard extends StatefulWidget {
  const ConfirmEmailCard({super.key, required this.parent, this.onCheck});

  /// A parent (limited home) or a coach/swimmer (blocked screen).
  final bool parent;

  /// Called by "I've confirmed": check again.
  final VoidCallback? onCheck;

  @override
  State<ConfirmEmailCard> createState() => _ConfirmEmailCardState();
}

class _ConfirmEmailCardState extends State<ConfirmEmailCard> {
  bool _sending = false;
  String? _note;

  String get _email =>
      EmailCheck.justSentTo ??
      Supabase.instance.client.auth.currentUser?.email ??
      'your email';

  Future<void> _send() async {
    final email = Supabase.instance.client.auth.currentUser?.email;
    if (email == null) return;
    setState(() {
      _sending = true;
      _note = null;
    });
    try {
      await EmailCheck.sendLink(email);
      _note = 'Sent. It can take a few minutes. Check Spam too.';
    } on AuthException catch (e) {
      _note = e.message;
    } catch (_) {
      _note = 'Could not send it. Please try again later.';
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.mark_email_unread_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('Confirm your email', style: text.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              widget.parent
                  ? 'Tap the link we sent to $_email to unlock everything. '
                        'Until then you can link your child and see their '
                        'summary.'
                  : 'Tap the link we sent to $_email to start using '
                        'SwimHQ.',
            ),
            const SizedBox(height: 4),
            Text(
              "Can't find it? Check your Spam or Junk folder.",
              style: text.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _sending ? null : _send,
                  child: Text(_sending ? 'Sending…' : 'Send the link again'),
                ),
                if (widget.onCheck != null)
                  FilledButton(
                    onPressed: widget.onCheck,
                    child: const Text("I've confirmed"),
                  ),
              ],
            ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_note!, style: text.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}
