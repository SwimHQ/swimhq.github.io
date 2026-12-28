import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../account_type.dart';
import '../legal.dart';
import '../brand/swimhq_logo.dart';
import '../config.dart';
import '../email_check.dart';
import '../invite/invite_link.dart';
import '../password_reset.dart';
import 'password_screens.dart';
import '../widgets/password_field.dart';

/// Email and password sign-in, with a switch to create an account.
/// Google and Apple sign-in come in a later phase.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.initialMessage});

  /// A note to show under the buttons, such as "that reset link expired".
  final String? initialMessage;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  /// The invite link this page was opened with, if any.
  final PendingInvite? _invite = PendingInvite.current;

  /// The club join link this page was opened with, if any.
  final PendingJoin? _join = PendingJoin.current;

  /// Someone who opened an invite or join link is most likely new.
  late bool _creating = _invite != null || _join != null;

  /// The account types offered when making an account. A join link for
  /// parents and swimmers doesn't offer Coach.
  late final List<String> _offeredTypes = _invite != null
      ? accountTypes.keys.toList()
      : (_join?.accountTypes ?? accountTypes.keys.toList());

  /// Coach, parent or swimmer: asked when making an account. Picked
  /// already when there is only one choice.
  late String? _accountType =
      _invite?.accountType ??
      (_offeredTypes.length == 1 ? _offeredTypes.first : null);
  bool _busy = false;

  /// Ticked [agreeToLegalText]. Needed to create an account.
  bool _agreed = false;

  /// Set after a sign-up that needs email confirmation: the address the
  /// link went to. While set, the form is hidden and only the
  /// "check your email" note shows.
  String? _sentTo;
  late String? _message = widget.initialMessage;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final auth = Supabase.instance.client.auth;
    try {
      if (_creating) {
        if (_accountType == null) {
          setState(() {
            _busy = false;
            _message = _offeredTypes.length == 2
                ? 'Choose whether you are a ${_offeredTypes[0]} or a '
                      '${_offeredTypes[1]}.'
                : 'Choose whether you are a coach, a parent or a swimmer.';
          });
          return;
        }
        if (!_agreed) {
          setState(() {
            _busy = false;
            _message = 'Tick the box to agree to the terms and privacy policy.';
          });
          return;
        }
        final weak = checkPasswordStrength(_password.text);
        if (weak != null) {
          setState(() {
            _busy = false;
            _message = weak;
          });
          return;
        }
        final result = await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: {
            'full_name': _name.text.trim(),
            'account_type': _accountType,
            // When and which policy and terms they agreed to (legal.dart).
            ...legalAcceptance(),
            // Kept with the account so the invite still works after the
            // "confirm your email" step, even on another device.
            if (_invite != null) 'invite_code': _invite.code,
            if (_invite?.role != null) 'invite_role': _invite!.role,
            if (_join != null) 'join_token': _join.token,
          },
          // On the website, the confirmation email links back here.
          emailRedirectTo: linkBase().removeFragment().toString(),
        );
        if (result.session != null) {
          // Supabase's "Confirm email" is off: they are signed in already.
          // Send SwimHQ's own confirmation link (email_check.dart). Until
          // they tap it, parents get a limited home.
          final email = _email.text.trim();
          EmailCheck.justSentTo = email;
          try {
            await EmailCheck.sendLink(email);
          } catch (_) {
            // They can tap "Send the link again" on the home screen.
          }
        } else {
          final identities = result.user?.identities;
          if (identities != null && identities.isEmpty) {
            // The email already has a confirmed account. Supabase hides
            // this on purpose: no error and no email is sent. Say so,
            // so people don't wait for a link that never comes.
            _creating = false;
            _password.clear();
            _message =
                'This email already has a SwimHQ account. Sign in below, '
                'or tap "Forgot password?" if you don\'t know the password.';
          } else {
            _sentTo = _email.text.trim();
            _password.clear();
          }
        }
      } else {
        await auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } on AuthException catch (e) {
      _message = e.message;
    } catch (e) {
      _message = 'Something went wrong. Please try again.';
    }
    if (mounted) setState(() => _busy = false);
  }

  /// "Send it again" on the check-your-email note.
  bool _resending = false;
  String? _resendNote;

  Future<void> _resend() async {
    final email = _sentTo;
    if (email == null) return;
    setState(() {
      _resending = true;
      _resendNote = null;
    });
    try {
      await Supabase.instance.client.auth.resend(
        type: OtpType.signup,
        email: email,
        emailRedirectTo: linkBase().removeFragment().toString(),
      );
      _resendNote = 'Sent again. It can take a few minutes.';
    } on AuthException catch (e) {
      _resendNote = e.message;
    } catch (_) {
      _resendNote = 'Could not send it. Please try again later.';
    }
    if (mounted) setState(() => _resending = false);
  }

  void _backToSignIn() => setState(() {
    _resendNote = null;
    _sentTo = null;
    _creating = false;
    _message = null;
  });

  /// Shown instead of the form once the confirmation email is sent.
  Widget _checkEmail(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: SwimHQLogo.stacked(height: 112)),
        const SizedBox(height: 32),
        Icon(
          Icons.mark_email_unread_outlined,
          size: 56,
          color: theme.colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(
          'Check your email',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        Text(
          'We sent a link to $_sentTo. Tap it to confirm your account, '
          'then sign in.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          "Can't find it? Check your Spam folder.",
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: _resending ? null : _resend,
          child: Text(_resending ? 'Sending…' : 'Send the email again'),
        ),
        if (_resendNote != null)
          Text(
            _resendNote!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _backToSignIn,
          child: const Text('Back to sign in'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_sentTo != null) {
      return Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: _checkEmail(context),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: SwimHQLogo.stacked(height: 112)),
                  const SizedBox(height: 24),
                  if (_invite != null) ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.mail_outline),
                        title: const Text("You've been invited to a swim club"),
                        subtitle: Text(
                          _creating
                              ? _invite.role == 'swimmer'
                                    ? 'Create your swimmer account here and '
                                          'you are linked straight away.'
                                    : 'Create your account. You will be '
                                          'linked once you sign in.'
                              : 'Sign in to accept the invite.',
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_join != null && _invite == null) ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.qr_code_2),
                        title: const Text('Join your swim club'),
                        subtitle: Text(
                          _creating
                              ? 'Create your account first. Then you pick '
                                    'your swimmer and type their birthday.'
                              : 'Sign in to continue joining.',
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_creating) ...[
                    Text(
                      'I am a',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: [
                        for (final type in _offeredTypes)
                          ButtonSegment(
                            value: type,
                            label: Text(accountTypes[type]!),
                          ),
                      ],
                      selected: {?_accountType},
                      emptySelectionAllowed: true,
                      onSelectionChanged: (picked) => setState(
                        () =>
                            _accountType = picked.isEmpty ? null : picked.first,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _name,
                      decoration: const InputDecoration(labelText: 'Full name'),
                      autofillHints: const [AutofillHints.name],
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _email,
                    decoration: const InputDecoration(labelText: 'Email'),
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                  ),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: _password,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      helperText: _creating
                          ? 'At least $minPasswordLength characters'
                          : null,
                    ),
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => _busy ? null : _submit(),
                  ),
                  if (!_creating)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _busy
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => ForgotPasswordScreen(
                                    email: _email.text.trim(),
                                  ),
                                ),
                              ),
                        child: const Text('Forgot password?'),
                      ),
                    ),
                  if (_creating) ...[
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      value: _agreed,
                      onChanged: _busy
                          ? null
                          : (v) => setState(() => _agreed = v ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: const Text(agreeToLegalText),
                    ),
                    // Under the tick box, not inside it: inside, screen readers
                    // can't tell the links from the box.
                    Wrap(
                      spacing: 16,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 32),
                          ),
                          onPressed: () => openLegalPage(privacyPolicyUrl),
                          child: const Text('Read the privacy policy'),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 32),
                          ),
                          onPressed: () => openLegalPage(termsUrl),
                          child: const Text('Read the terms of use'),
                        ),
                      ],
                    ),
                  ],
                  SizedBox(height: _creating ? 20 : 8),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(_creating ? 'Create account' : 'Sign in'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _creating = !_creating;
                            _message = null;
                          }),
                    child: Text(
                      _creating
                          ? 'I already have an account'
                          : 'New here? Create an account',
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Text(_message!, textAlign: TextAlign.center),
                  ],
                  const SizedBox(height: 24),
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      TextButton(
                        onPressed: () => openLegalPage(privacyPolicyUrl),
                        child: const Text('Privacy policy'),
                      ),
                      TextButton(
                        onPressed: () => openLegalPage(termsUrl),
                        child: const Text('Terms of use'),
                      ),
                      TextButton(
                        onPressed: () => openLegalPage(cookiePolicyUrl),
                        child: const Text('Cookies'),
                      ),
                      TextButton(
                        onPressed: () => openLegalPage(deleteAccountUrl),
                        child: const Text('Delete an account'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Shows which Supabase project this build talks to, to
                  // help spot a wrong address. The address is not secret.
                  Text(
                    'Server: ${Uri.tryParse(AppConfig.supabaseUrl)?.host ?? AppConfig.supabaseUrl}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
