import 'package:material_ui/material_ui.dart';

import '../legal.dart';
import '../logic.dart';
import '../models.dart';

/// What the coach typed into the swimmer form.
class SwimmerFormResult {
  SwimmerFormResult(
    this.firstName,
    this.lastName,
    this.birthDate,
    this.gender,
    this.groupId, {
    this.nickname,
  });
  final String firstName;
  final String lastName;
  final DateTime birthDate;
  final String gender;

  /// Only used when adding a swimmer (their first group).
  final String? groupId;

  /// Null when the swimmer has no nickname.
  final String? nickname;
}

/// Opens the "Add swimmer" form, or "Edit details" when [swimmer] is given.
/// Without [canChangeGender] the Male/Female choice and the nickname are
/// hidden (parents' edit form).
/// [groups] are the groups a new swimmer can start in. When adding,
/// [firstName], [lastName], [gender] and [birthDate] fill the form in, and [note] is
/// shown at the top (e.g. "Age 12 at the meet").
Future<SwimmerFormResult?> showSwimmerForm(
  BuildContext context, {
  Swimmer? swimmer,
  List<Group> groups = const [],
  String? startGroupId,
  String? firstName,
  String? lastName,
  String? gender,
  DateTime? birthDate,
  String? note,
  bool canChangeGender = true,
}) {
  return showDialog<SwimmerFormResult>(
    context: context,
    builder: (_) => _SwimmerForm(
      swimmer: swimmer,
      groups: groups,
      startGroupId: startGroupId,
      firstName: firstName,
      lastName: lastName,
      gender: gender,
      birthDate: birthDate,
      note: note,
      canChangeGender: canChangeGender,
    ),
  );
}

class _SwimmerForm extends StatefulWidget {
  const _SwimmerForm({
    this.swimmer,
    required this.groups,
    required this.startGroupId,
    this.firstName,
    this.lastName,
    this.gender,
    this.birthDate,
    this.note,
    this.canChangeGender = true,
  });
  final Swimmer? swimmer;
  final List<Group> groups;
  final String? startGroupId;
  final String? firstName;
  final String? lastName;
  final String? gender;
  final DateTime? birthDate;
  final String? note;

  /// False for parents: they can fix the name and birthday only, not the
  /// gender or the nickname.
  final bool canChangeGender;

  @override
  State<_SwimmerForm> createState() => _SwimmerFormState();
}

class _SwimmerFormState extends State<_SwimmerForm> {
  late final _first = TextEditingController(
    text: widget.swimmer?.firstName ?? widget.firstName ?? '',
  );
  late final _last = TextEditingController(
    text: widget.swimmer?.lastName ?? widget.lastName ?? '',
  );
  late final _nickname = TextEditingController(
    text: widget.swimmer?.nickname ?? '',
  );
  late DateTime? _birth = widget.swimmer?.birthDate ?? widget.birthDate;
  late String? _gender = widget.swimmer?.gender ?? widget.gender;
  late String? _groupId = widget.startGroupId;
  String? _error;

  /// Ticked [coachConsentText]. Needed to add a swimmer.
  bool _consent = false;

  bool get _adding => widget.swimmer == null;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _nickname.dispose();
    super.dispose();
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birth ?? DateTime(now.year - 10, 1, 1),
      firstDate: DateTime(now.year - 80),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.input,
      helpText: 'Date of birth',
    );
    if (picked != null) setState(() => _birth = picked);
  }

  void _save() {
    final first = _first.text.trim();
    final last = _last.text.trim();
    String? problem;
    if (first.isEmpty || last.isEmpty) {
      problem = 'Enter a first and last name.';
    } else if (_birth == null) {
      problem = 'Choose the date of birth.';
    } else if (_gender == null) {
      problem = 'Choose male or female (used for the Hall of Fame).';
    } else if (_adding && !_consent) {
      problem = 'Tick the box once a parent or guardian has agreed.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.pop(
      context,
      SwimmerFormResult(
        first,
        last,
        _birth!,
        _gender!,
        _groupId,
        nickname: tidyNickname(_nickname.text),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_adding ? 'Add a swimmer' : 'Edit details'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.note != null) ...[
              Text(widget.note!),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _first,
              autofocus: _adding,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'First name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _last,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Last name'),
            ),
            if (widget.canChangeGender) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _nickname,
                maxLength: 30,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nickname (optional)',
                  helperText: 'Teammates and family can see it.',
                  counterText: '',
                ),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _pickBirthDate,
              icon: const Icon(Icons.cake_outlined),
              label: Text(
                _birth == null
                    ? 'Date of birth'
                    : '${formatDate(_birth!)}  (age ${ageOn(_birth!)})',
              ),
            ),
            if (widget.canChangeGender) ...[
              const SizedBox(height: 16),
              SegmentedButton<String>(
                emptySelectionAllowed: true,
                segments: const [
                  ButtonSegment(value: 'male', label: Text('Male')),
                  ButtonSegment(value: 'female', label: Text('Female')),
                ],
                selected: {?_gender},
                onSelectionChanged: (s) =>
                    setState(() => _gender = s.isEmpty ? null : s.first),
              ),
            ],
            if (_adding) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: _groupId,
                decoration: const InputDecoration(labelText: 'First group'),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('No group yet (Unassigned)'),
                  ),
                  for (final g in widget.groups)
                    DropdownMenuItem(
                      value: g.id,
                      child: Text('${g.name} (level ${g.level})'),
                    ),
                ],
                onChanged: (v) => setState(() => _groupId = v),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _consent,
                onChanged: (v) => setState(() => _consent = v ?? false),
                title: const Text(coachConsentText),
              ),
            ],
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
        FilledButton(
          onPressed: _save,
          child: Text(_adding ? 'Add swimmer' : 'Save'),
        ),
      ],
    );
  }
}
