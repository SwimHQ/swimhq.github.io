import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import 'common.dart';

/// The id, full_name and nickname of these people. Leaves the nickname out
/// until the "coach nicknames" SQL is run.
Future<List<Map<String, dynamic>>> loadCoachProfiles(List<String> ids) async {
  try {
    return await db
        .from('profiles')
        .select('id, full_name, nickname')
        .inFilter('id', ids);
  } catch (_) {
    return db.from('profiles').select('id, full_name').inFilter('id', ids);
  }
}

/// The names of the coaches in charge of a group.
Future<List<CoachName>> loadGroupCoachNames(String groupId) async {
  final rows = await db
      .from('group_coaches')
      .select('user_id')
      .eq('group_id', groupId);
  final ids = [for (final r in rows) r['user_id'] as String];
  if (ids.isEmpty) return const [];
  final names = <CoachName>[
    for (final p in await loadCoachProfiles(ids))
      (
        name: (p['full_name'] as String?)?.trim() ?? '',
        nickname: tidyCoachNickname(p['nickname'] as String?),
      ),
  ];
  // Named coaches first, A to Z; any without a name last.
  names.sort((a, b) {
    if (a.name.isEmpty != b.name.isEmpty) return a.name.isEmpty ? 1 : -1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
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
  late Future<List<CoachName>> _names = loadGroupCoachNames(widget.groupId);

  @override
  void didUpdateWidget(GroupCoachesTile old) {
    super.didUpdateWidget(old);
    if (old.groupId != widget.groupId) {
      _names = loadGroupCoachNames(widget.groupId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CoachName>>(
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
