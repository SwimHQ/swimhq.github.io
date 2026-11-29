import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// "My details" on the home screen: the signed-in person's own name,
/// email and phone, with an Edit button. Works the same for coaches,
/// parents and swimmers. Only the name and phone can be changed here
/// (the database allows nothing else).
class MyProfileCard extends StatefulWidget {
  const MyProfileCard({super.key});

  @override
  State<MyProfileCard> createState() => _MyProfileCardState();
}

class _MyProfileCardState extends State<MyProfileCard> {
  late Future<Map<String, dynamic>?> _profile = _load();

  Future<Map<String, dynamic>?> _load() async {
    final user = db.auth.currentUser;
    if (user == null) return null;
    return await db
        .from('profiles')
        .select('full_name, email, phone')
        .eq('id', user.id)
        .maybeSingle();
  }

  Future<void> _edit(Map<String, dynamic> p) async {
    final result = await showDialog<({String name, String phone})>(
      context: context,
      builder: (_) => _EditProfileDialog(
        name: p['full_name'] as String? ?? '',
        phone: p['phone'] as String? ?? '',
      ),
    );
    if (result == null || !mounted) return;
    final ok = await runAction(
      context,
      () => db
          .from('profiles')
          .update({
            'full_name': result.name,
            'phone': result.phone.isEmpty ? null : result.phone,
          })
          .eq('id', db.auth.currentUser!.id),
      done: 'Your details are saved.',
    );
    if (ok && mounted) setState(() => _profile = _load());
  }

  @override
  Widget build(BuildContext context) {
    final email = db.auth.currentUser?.email ?? '';
    return FutureBuilder<Map<String, dynamic>?>(
      future: _profile,
      builder: (context, snapshot) {
        final p = snapshot.data;
        final name = (p?['full_name'] as String?)?.trim() ?? '';
        final phone = (p?['phone'] as String?)?.trim() ?? '';
        return Card(
          child: ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(name.isEmpty ? 'Add your name' : name),
            subtitle: Text(
              [email, if (phone.isNotEmpty) phone].join('  ·  '),
            ),
            trailing: p == null
                ? null
                : OutlinedButton.icon(
                    onPressed: () => _edit(p),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit'),
                  ),
          ),
        );
      },
    );
  }
}

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog({required this.name, required this.phone});
  final String name;
  final String phone;

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final _name = TextEditingController(text: widget.name);
  late final _phone = TextEditingController(text: widget.phone);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter your name.');
      return;
    }
    Navigator.pop(context, (name: name, phone: _phone.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('My details'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Mobile number (optional)',
                hintText: 'e.g. 0917 123 4567',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your coaches can see your name and number.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
