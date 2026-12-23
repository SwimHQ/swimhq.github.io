import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../screens/schedule_forms.dart';
import 'common.dart';

/// On a swimmer's page (coaches only): the sessions in their group that
/// are only for some swimmers (e.g. varsity AM), with a switch to put this
/// swimmer on or off each one. Shows nothing if the group has none.
class SwimmerExtraSessions extends StatefulWidget {
  const SwimmerExtraSessions({
    super.key,
    required this.swimmerId,
    this.onChanged,
  });
  final String swimmerId;
  final VoidCallback? onChanged;

  @override
  State<SwimmerExtraSessions> createState() => _SwimmerExtraSessionsState();
}

class _SwimmerExtraSessionsState extends State<SwimmerExtraSessions> {
  late Future<List<Map<String, dynamic>>> _rows = _load();

  Future<List<Map<String, dynamic>>> _load() async =>
      List<Map<String, dynamic>>.from(
        await db.rpc(
          'swimmer_extra_sessions',
          params: {'p_swimmer_id': widget.swimmerId},
        ),
      )..sort(
        byDayThenStart(
          (r) => (r['weekday'] as num).toInt(),
          (r) => _minutes(r['start_time']),
        ),
      );

  Future<void> _set(Map<String, dynamic> row, bool on) async {
    final from = await askFromDate(
      context,
      title: on ? 'Add from which day?' : 'Take off from which day?',
      message: 'Sessions before this day stay as they were for this swimmer.',
      initial: dateOnly(),
    );
    if (from == null || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_swimmer_in_session',
        params: {
          'p_weekly_session_id': row['weekly_session_id'],
          'p_swimmer_id': widget.swimmerId,
          'p_included': on,
          'p_from': dbDate(from),
        },
      ),
      done: on
          ? 'Added from ${formatDayShort(from)}.'
          : 'Taken off from ${formatDayShort(from)}.',
    );
    if (ok && mounted) {
      setState(() => _rows = _load());
      widget.onChanged?.call();
    }
  }

  /// The session's name, and its group when it isn't the swimmer's own.
  Widget? _subtitle(Map<String, dynamic> r) {
    final parts = [
      if (r['label'] != null) r['label'] as String,
      if (r['group_name'] != null) '${r['group_name']} session',
    ];
    return parts.isEmpty ? null : Text(parts.join('  ·  '));
  }

  int _minutes(Object? t) {
    final parts = (t as String).split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _rows,
      builder: (context, snapshot) {
        final rows = snapshot.data;
        if (rows == null || rows.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                'Extra sessions',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 2, 16, 4),
              child: Text(
                'Sessions only some swimmers do, including other groups\' '
                'sessions. They are optional: coming adds half a session to '
                'attendance, and missing one is not counted.',
              ),
            ),
            for (final r in rows)
              SwitchListTile(
                value: r['included'] == true,
                onChanged: r['can_edit'] == true ? (on) => _set(r, on) : null,
                title: Text(
                  '${weekdayNames[(r['weekday'] as num).toInt() - 1]}  '
                  '${timeRange(_minutes(r['start_time']), _minutes(r['end_time']))}',
                ),
                subtitle: _subtitle(r),
              ),
          ],
        );
      },
    );
  }
}
