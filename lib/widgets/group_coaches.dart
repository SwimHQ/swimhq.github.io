import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import 'common.dart';

/// The full names of the coaches in charge of a group.
Future<List<String>> loadGroupCoachNames(String groupId) async {
  final rows = await db
      .from('group_coaches')
      .select('user_id')
      .eq('group_id', groupId);
  final ids = [for (final r in rows) r['user_id'] as String];
  if (ids.isEmpty) return const [];
  final people = await db
      .from('profiles')
      .select('id, full_name')
      .inFilter('id', ids);
  final names = [for (final p in people) (p['full_name'] as String?) ?? ''];
  // Named coaches first, A to Z; any without a name last.
  names.sort((a, b) {
    if (a.trim().isEmpty != b.trim().isEmpty) return a.trim().isEmpty ? 1 : -1;
    return a.toLowerCase().compareTo(b.toLowerCase());
  });
  return names;
}

/// One line showing who is in charge of a group, like
/// "Coaches in charge: Coach Miguel and Coach Jhazee".
/// With [onEdit], tapping it lets a coach change the list.
class GroupCoachesTile extends StatefulWidget {
  const GroupCoachesTile({
    super.key,
    required this.groupId,
    this.groupName,
    this.onEdit,
  });
  final String groupId;

  /// Shown as the title when given (swimmers' and parents' view).
  final String? groupName;
  final VoidCallback? onEdit;

  @override
  State<GroupCoachesTile> createState() => _GroupCoachesTileState();
}

class _GroupCoachesTileState extends State<GroupCoachesTile> {
  late Future<List<String>> _names = loadGroupCoachNames(widget.groupId);

  @override
  void didUpdateWidget(GroupCoachesTile old) {
    super.didUpdateWidget(old);
    if (old.groupId != widget.groupId) {
      _names = loadGroupCoachNames(widget.groupId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<String>>(
      future: _names,
      builder: (context, snapshot) {
        final names = snapshot.data;
        final String line;
        if (snapshot.hasError) {
          line = 'Could not load the coaches.';
        } else if (names == null) {
          line = 'Loading coaches...';
        } else if (names.isEmpty) {
          line = 'No coach assigned yet';
        } else {
          final label = names.length == 1
              ? 'Coach in charge'
              : 'Coaches in charge';
          line = '$label: ${coachesInCharge(names)}';
        }
        final group = widget.groupName;
        return ListTile(
          leading: const Icon(Icons.sports),
          title: Text(group ?? line),
          subtitle: group == null ? null : Text(line),
          trailing: widget.onEdit == null ? null : const Icon(Icons.edit),
          onTap: widget.onEdit,
        );
      },
    );
  }
}
