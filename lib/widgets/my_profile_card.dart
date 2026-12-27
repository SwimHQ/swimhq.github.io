import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../legal.dart';
import '../models.dart';
import 'common.dart';
import 'delete_account_dialog.dart';

/// The result of the "My details" dialog. [birthDate] and [nickname]
/// are only used for coaches.
typedef ProfileEdit = ({
  String name,
  String phone,
  DateTime? birthDate,
  String? nickname,
});

/// "My details" in Settings (and on the coaches' home screen): the signed-in person's own name,
/// email and phone, with an Edit button. Works the same for coaches,
/// parents and swimmers. Coaches can also add their birthday, which shows
/// in Upcoming birthdays on the Team Calendar tab, and a nickname, which
/// shows on their training groups. Only these can be
/// changed here (the database allows nothing else).
class MyProfileCard extends StatefulWidget {
  const MyProfileCard({super.key, this.showLinks = true});

  /// Shows Privacy policy and Delete my account in the card. Settings
  /// shows them at its bottom instead.
  final bool showLinks;

  @override
  State<MyProfileCard> createState() => _MyProfileCardState();
}

class _MyProfileCardState extends State<MyProfileCard> {
  late Future<Map<String, dynamic>?> _profile = _load();

  /// The profile, plus 'is_coach' (coach in any club), and 'has_birthday'
  /// and 'has_nickname' (false until that update is run on the database).
  Future<Map<String, dynamic>?> _load() async {
    final user = db.auth.currentUser;
    if (user == null) return null;
    final coachRows = await db
        .from('club_members')
        .select('id')
        .eq('user_id', user.id)
        .inFilter('role', ['head_coach', 'assistant_coach'])
        .limit(1);
    Map<String, dynamic>? p;
    // Newest columns first; each step back leaves out one the database may
    // not have yet.
    var extras = ', birth_date, nickname';
    while (true) {
      try {
        p = await db
            .from('profiles')
            .select('full_name, email, phone$extras')
            .eq('id', user.id)
            .maybeSingle();
        break;
      } catch (_) {
        if (extras.isEmpty) rethrow;
        extras = extras.contains('nickname') ? ', birth_date' : '';
      }
    }
    if (p == null) return null;
    return {
      ...p,
      'is_coach': (coachRows as List).isNotEmpty,
      'has_birthday': extras.contains('birth_date'),
      'has_nickname': extras.contains('nickname'),
    };
  }

  Future<void> _edit(Map<String, dynamic> p) async {
    final askBirthday = p['is_coach'] == true && p['has_birthday'] == true;
    final askNickname = p['is_coach'] == true && p['has_nickname'] == true;
    final birth = p['birth_date'] as String?;
    final result = await showDialog<ProfileEdit>(
      context: context,
      builder: (_) => EditProfileDialog(
        name: p['full_name'] as String? ?? '',
        phone: p['phone'] as String? ?? '',
        askBirthday: askBirthday,
        birthDate: birth == null ? null : DateTime.parse(birth),
        askNickname: askNickname,
        nickname: p['nickname'] as String?,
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
            if (askBirthday)
              'birth_date': result.birthDate == null
                  ? null
                  : dbDate(result.birthDate!),
            if (askNickname) 'nickname': result.nickname,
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
        final birth = p?['birth_date'] as String?;
        return Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _details(p, name, email, phone, birth),
              if (p != null && widget.showLinks) const AccountLinks(),
            ],
          ),
        );
      },
    );
  }

  Widget _details(
    Map<String, dynamic>? p,
    String name,
    String email,
    String phone,
    String? birth,
  ) {
    return ListTile(
      leading: const Icon(Icons.account_circle_outlined),
      title: Text(
        name.isEmpty
            ? 'Add your name'
            : withNickname(name, tidyNickname(p?['nickname'] as String?)),
      ),
      subtitle: Text(
        [
          email,
          if (phone.isNotEmpty) phone,
          if (birth != null) 'Birthday ${formatDate(DateTime.parse(birth))}',
        ].join('  ·  '),
      ),
      trailing: p == null
          ? null
          : OutlinedButton.icon(
              onPressed: () => _edit(p),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
    );
  }
}

/// The policies, the licences and "Delete my account", side by side.
class AccountLinks extends StatelessWidget {
  const AccountLinks({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
    child: Wrap(
      alignment: WrapAlignment.end,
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
          onPressed: () =>
              showLicensePage(context: context, applicationName: 'SwimHQ'),
          child: const Text('Open-source licences'),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => showDeleteAccountDialog(context),
          icon: const Icon(Icons.delete_forever_outlined, size: 18),
          label: const Text('Delete my account'),
        ),
      ],
    ),
  );
}

/// The "My details" dialog. Pops with a [ProfileEdit] when saved.
class EditProfileDialog extends StatefulWidget {
  const EditProfileDialog({
    super.key,
    required this.name,
    required this.phone,
    this.askBirthday = false,
    this.birthDate,
    this.askNickname = false,
    this.nickname,
  });
  final String name;
  final String phone;

  /// True for coaches: shows the optional birthday.
  final bool askBirthday;
  final DateTime? birthDate;

  /// True for coaches: shows the optional nickname.
  final bool askNickname;
  final String? nickname;

  @override
  State<EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<EditProfileDialog> {
  late final _name = TextEditingController(text: widget.name);
  late final _phone = TextEditingController(text: widget.phone);
  late final _nickname = TextEditingController(text: widget.nickname ?? '');
  late DateTime? _birth = widget.birthDate;
  String? _error;

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birth ?? DateTime(now.year - 30, 1, 1),
      firstDate: DateTime(now.year - 100),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.input,
      helpText: 'Your birthday',
    );
    if (picked != null) setState(() => _birth = dateOnly(picked));
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _nickname.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter your name.');
      return;
    }
    Navigator.pop<ProfileEdit>(context, (
      name: name,
      phone: _phone.text.trim(),
      birthDate: widget.askBirthday ? _birth : null,
      nickname: widget.askNickname ? tidyCoachNickname(_nickname.text) : null,
    ));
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
            if (widget.askNickname) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _nickname,
                maxLength: 30,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nickname (optional)',
                  prefixText: 'Coach ',
                  helperText: 'Shows on your training groups.',
                  counterText: '',
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Mobile number (optional)',
                hintText: 'e.g. 0917 123 4567',
              ),
            ),
            if (widget.askBirthday) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickBirthday,
                      icon: const Icon(Icons.cake_outlined, size: 18),
                      label: Text(
                        _birth == null
                            ? 'Add your birthday (optional)'
                            : 'Birthday  ${formatDate(_birth!)}',
                      ),
                    ),
                  ),
                  if (_birth != null)
                    IconButton(
                      tooltip: 'Remove birthday',
                      onPressed: () => setState(() => _birth = null),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text(
              widget.askBirthday
                  ? 'Your club can see your name and number. Your birthday '
                        'shows in Upcoming birthdays on the Team Calendar.'
                  : 'Your coaches can see your name and number.',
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
