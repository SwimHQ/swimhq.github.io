import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'common.dart' show db;

/// "Delete my account" from My details. The person types DELETE to
/// confirm. The database refuses for a head coach (who must hand over
/// first) and explains why; the message shows in the dialog. When it
/// works, the person is signed out.
Future<void> showDeleteAccountDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const DeleteAccountDialog(),
);

class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key});

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _typed = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _ready => _typed.text.trim().toUpperCase() == 'DELETE';

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await db.rpc('delete_my_account');
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.code == 'PGRST202'
            ? 'Deleting accounts isn\'t switched on yet. Please try again '
                  'later.'
            : e.message;
      });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Something went wrong. Check your connection and try again.';
      });
      return;
    }
    // The account is gone, so this only clears the sign-in on this device.
    try {
      await db.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
    // Closes this dialog and any club screen under it.
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Delete my account?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This deletes your login, name, email, phone and birthday, '
              'your notifications, and your links to swimmers and clubs. '
              'It can\'t be undone.',
            ),
            const SizedBox(height: 12),
            const Text(
              'A swimmer\'s times and attendance belong to their club and '
              'are kept. To have those removed too, ask the club\'s head '
              'coach.',
            ),
            const SizedBox(height: 12),
            const Text('Head coaches: make someone else head coach first.'),
            const SizedBox(height: 16),
            TextField(
              controller: _typed,
              enabled: !_busy,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Type DELETE to confirm',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: _ready && !_busy ? _delete : null,
          child: Text(_busy ? 'Deleting…' : 'Delete my account'),
        ),
      ],
    );
  }
}
