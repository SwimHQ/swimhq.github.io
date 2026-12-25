import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';

/// Lets a coach pick the other record of [keep] (the same swimmer typed in
/// twice) from [others]. Likely matches (same last name or same birthday)
/// are listed first. Returns the picked swimmer, or null.
Future<Swimmer?> pickSwimmerToMerge(
  BuildContext context, {
  required Swimmer keep,
  required List<Swimmer> others,
}) {
  return showDialog<Swimmer>(
    context: context,
    builder: (_) => _PickDialog(keep: keep, others: others),
  );
}

/// True when [s] is probably another record of [keep].
bool looksLikeSameSwimmer(Swimmer keep, Swimmer s) =>
    s.lastName.trim().toLowerCase() == keep.lastName.trim().toLowerCase() ||
    s.firstName.trim().toLowerCase() == keep.firstName.trim().toLowerCase() ||
    (s.birthDate.year == keep.birthDate.year &&
        s.birthDate.month == keep.birthDate.month &&
        s.birthDate.day == keep.birthDate.day);

/// [others] sorted A to Z by last name, likely matches first.
List<Swimmer> mergeChoices(Swimmer keep, List<Swimmer> others) {
  final list = [
    for (final s in others)
      if (s.id != keep.id) s,
  ];
  list.sort((a, b) {
    final la = looksLikeSameSwimmer(keep, a);
    final lb = looksLikeSameSwimmer(keep, b);
    if (la != lb) return la ? -1 : 1;
    return compareSwimmers(a, b);
  });
  return list;
}

class _PickDialog extends StatefulWidget {
  const _PickDialog({required this.keep, required this.others});
  final Swimmer keep;
  final List<Swimmer> others;

  @override
  State<_PickDialog> createState() => _PickDialogState();
}

class _PickDialogState extends State<_PickDialog> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final words = _search.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    final shown = [
      for (final s in mergeChoices(widget.keep, widget.others))
        if (words.every((w) => s.searchName.toLowerCase().contains(w))) s,
    ];
    return AlertDialog(
      title: Text('Merge with ${widget.keep.fullName}'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Pick the other record of this swimmer (for example a '
              'misspelled name). Likely matches are at the top.',
            ),
            const SizedBox(height: 8),
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Search by name',
              ),
              onChanged: (v) => setState(() => _search = v.trim()),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? const Center(child: Text('No swimmers found.'))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final s = shown[i];
                        return ListTile(
                          dense: true,
                          title: Text(s.listName),
                          subtitle: Text(
                            [
                              'Born ${formatDate(s.birthDate)}',
                              if (!s.active) 'Left the club',
                              if (s.hasLogin) 'Has a login',
                            ].join('  ·  '),
                          ),
                          onTap: () => Navigator.pop(context, s),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Explains what a merge does and asks the coach to confirm. Returns true
/// if they pressed Merge.
Future<bool> confirmMerge(
  BuildContext context, {
  required Swimmer keep,
  required Swimmer copy,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Merge ${copy.fullName} into ${keep.fullName}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Everything saved under ${copy.fullName} (born '
              '${formatDate(copy.birthDate)}) moves to ${keep.fullName}: '
              'attendance, times and PBs, relays, meet sign-ups, dues, '
              'linked parents and their login.',
            ),
            const SizedBox(height: 12),
            Text(
              '${keep.fullName} keeps their own name, birthday, gender and '
              'group. If both were marked for the same session, '
              '${keep.firstName}\'s mark stays. Then ${copy.fullName} is '
              'removed. This can\'t be undone.',
            ),
            const SizedBox(height: 12),
            Text(
              'Want to keep ${copy.firstName}\'s record instead? Cancel, '
              'open ${copy.fullName} and merge from there.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Merge'),
        ),
      ],
    ),
  );
  return answer == true;
}
