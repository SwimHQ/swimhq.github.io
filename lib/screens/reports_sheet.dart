import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'attendance_report_screen.dart';
import 'meet_report_screen.dart';
import 'race_pace_screen.dart';

/// One "Reports" button for every report a coach can make. Tapping it
/// opens a list: pick the kind of report, then its own screen opens.
class ReportsButton extends StatelessWidget {
  const ReportsButton({super.key, required this.club, this.filled = false});
  final Membership club;

  /// A filled button (stands out) instead of an outlined one.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    const icon = Icon(Icons.summarize_outlined);
    const label = Text('Reports');
    void open() => showReportsSheet(context, club);
    return filled
        ? FilledButton.tonalIcon(onPressed: open, icon: icon, label: label)
        : OutlinedButton.icon(onPressed: open, icon: icon, label: label);
  }
}

/// The kinds of report, in the order they show.
const reportKinds = [
  (
    'attendance',
    Icons.fact_check_outlined,
    'Attendance report',
    'Monthly + overall ranking with venue, Late and Early-Up (PDF or Excel)',
  ),
  (
    'meet',
    Icons.emoji_events_outlined,
    'Meet report',
    'Medals, most improved and every swim for one meet (Word or PDF)',
  ),
  (
    'race_pace',
    Icons.speed,
    'Race pace sheet',
    'Goal splits and training paces for a whole group (print or PDF)',
  ),
];

Future<void> showReportsSheet(BuildContext context, Membership club) async {
  final kind = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Which report?',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final (key, icon, title, about) in reportKinds)
            ListTile(
              leading: Icon(icon),
              title: Text(title),
              subtitle: Text(about),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).pop(key),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (kind == null || !context.mounted) return;
  final navigator = Navigator.of(context);
  switch (kind) {
    case 'attendance':
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => AttendanceReportScreen(club: club),
        ),
      );
    case 'meet':
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => MeetReportScreen(club: club)),
      );
    case 'race_pace':
      await _pickGroupForRacePace(context, club);
  }
}

/// Race pace sheets are made for one group: ask which, then open it.
Future<void> _pickGroupForRacePace(
  BuildContext context,
  Membership club,
) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  List<Group> groups;
  List<Swimmer> swimmers;
  try {
    final results = await Future.wait([
      db.from('groups').select().eq('club_id', club.clubId),
      selectAllRows(
        () => db
            .from('swimmers')
            .select(swimmerColumns)
            .eq('club_id', club.clubId)
            .eq('status', 'active')
            .order('id'),
      ),
    ]);
    groups = sortGroups([for (final r in results[0]) Group.fromRow(r)]);
    swimmers = [for (final r in results[1]) Swimmer.fromRow(r)]
      ..sort(compareSwimmers);
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not load groups. Please try again.')),
    );
    return;
  }
  final withSwimmers = [
    for (final g in groups)
      if (swimmers.any((s) => s.currentGroupId == g.id)) g,
  ];
  if (!context.mounted) return;
  if (withSwimmers.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(content: Text('No groups with swimmers yet.')),
    );
    return;
  }
  final group = await showDialog<Group>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Race pace sheet for which group?'),
      children: [
        for (final g in withSwimmers)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(g),
            child: Text(g.name),
          ),
      ],
    ),
  );
  if (group == null) return;
  navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => GroupRacePaceScreen(
        groupName: group.name,
        swimmers: [
          for (final s in swimmers)
            if (s.currentGroupId == group.id) s,
        ],
      ),
    ),
  );
}
