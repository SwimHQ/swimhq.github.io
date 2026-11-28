import 'package:material_ui/material_ui.dart';

/// Asks the head coach to confirm deleting a swimmer for good. The Delete
/// button only works once they type the swimmer's first name, so it can't
/// be pressed by accident. Returns true if they confirmed.
Future<bool> confirmDeleteSwimmer(
  BuildContext context, {
  required String firstName,
  required String fullName,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (_) =>
        DeleteSwimmerDialog(firstName: firstName, fullName: fullName),
  );
  return answer == true;
}

class DeleteSwimmerDialog extends StatefulWidget {
  const DeleteSwimmerDialog({
    super.key,
    required this.firstName,
    required this.fullName,
  });
  final String firstName;
  final String fullName;

  @override
  State<DeleteSwimmerDialog> createState() => _DeleteSwimmerDialogState();
}

class _DeleteSwimmerDialogState extends State<DeleteSwimmerDialog> {
  final _typed = TextEditingController();

  bool get _matches =>
      _typed.text.trim().toLowerCase() ==
      widget.firstName.trim().toLowerCase();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('Delete ${widget.fullName}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This removes the swimmer for good, with all their attendance, '
            'times, PBs and group history. Their login and their parents\' '
            'logins will no longer see this club. This can\'t be undone.',
          ),
          const SizedBox(height: 12),
          const Text(
            'If they just stopped coming, use "Mark as left the club" '
            'instead. That keeps their history.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _typed,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Type "${widget.firstName}" to confirm',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colours.error,
            foregroundColor: colours.onError,
          ),
          onPressed: _matches ? () => Navigator.pop(context, true) : null,
          child: const Text('Delete'),
        ),
      ],
    );
  }
}
