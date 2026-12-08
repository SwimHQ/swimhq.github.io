import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../legal.dart';

/// Shown after sign-in when the account has not yet agreed to the current
/// privacy policy and terms of use (for example accounts made before they
/// existed or changed). The app opens only after agreeing.
class AcceptTermsScreen extends StatefulWidget {
  const AcceptTermsScreen({super.key, required this.onAccepted, this.save});

  final VoidCallback onAccepted;

  /// Saves the acceptance. Tests pass their own; normally it updates the
  /// signed-in user's metadata.
  final Future<void> Function(Map<String, dynamic> data)? save;

  @override
  State<AcceptTermsScreen> createState() => _AcceptTermsScreenState();
}

class _AcceptTermsScreenState extends State<AcceptTermsScreen> {
  bool _agreed = false;
  bool _busy = false;
  String? _message;

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final data = legalAcceptance();
      final save = widget.save;
      if (save != null) {
        await save(data);
      } else {
        await Supabase.instance.client.auth.updateUser(
          UserAttributes(data: data),
        );
      }
      widget.onAccepted();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = 'Could not save. Check your connection and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Our privacy policy and terms',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'SwimHQ has a privacy policy and terms of use that explain '
                    'how your information is kept safe and the rules for using '
                    'the app. Please read and agree to them to keep using '
                    'SwimHQ.',
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 16,
                    children: [
                      TextButton(
                        onPressed: () => openLegalPage(privacyPolicyUrl),
                        child: const Text('Read the privacy policy'),
                      ),
                      TextButton(
                        onPressed: () => openLegalPage(termsUrl),
                        child: const Text('Read the terms of use'),
                      ),
                    ],
                  ),
                  CheckboxListTile(
                    value: _agreed,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _agreed = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'I agree to the terms of use and privacy policy, and I '
                      'am $ownLoginAge or older or my parent or guardian '
                      'agreed.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _agreed && !_busy ? _accept : null,
                    child: const Text('Agree and continue'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => Supabase.instance.client.auth.signOut(),
                    child: const Text('Sign out'),
                  ),
                  TextButton(
                    onPressed: () => openLegalPage(deleteAccountUrl),
                    child: const Text('I don\'t agree: delete my account'),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Text(_message!, textAlign: TextAlign.center),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
