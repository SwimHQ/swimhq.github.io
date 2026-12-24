import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../settings/settings_button.dart';
import '../logic.dart';
import '../models.dart';
import '../time_checks.dart';
import '../widgets/common.dart';
import 'time_form.dart';

/// How many of the times saved by the uploads [importIds] look wrong,
/// compared with the other times of the same swimmers. Shown after an
/// upload (a Seasonal report saves one upload per meet).
/// Returns 0 when the check can't run (it never blocks an upload).
Future<int> countUploadIssues(
  String clubId,
  Set<String> importIds,
  List<String> swimmerIds,
) async {
  if (importIds.isEmpty || swimmerIds.isEmpty) return 0;
  try {
    final ids = swimmerIds.toSet().toList();
    final rows = <Map<String, dynamic>>[];
    // A few hundred ids at a time keeps the web address short enough.
    for (var i = 0; i < ids.length; i += 150) {
      final part = ids.sublist(i, i + 150 > ids.length ? ids.length : i + 150);
      rows.addAll(
        await selectAllRows(
          () => db
              .from('swim_results')
              .select(_checkColumns)
              .eq('club_id', clubId)
              .inFilter('swimmer_id', part)
              .order('id'),
        ),
      );
    }
    final times = [for (final r in rows) _checkedTime(r, const {})];
    return findTimeIssues(times)
        .where((i) => importIds.contains(i.time.importId))
        .length;
  } catch (_) {
    return 0;
  }
}

const _checkColumns =
    'id, swimmer_id, course, stroke, distance, time_cs, meet_name, '
    'swim_date, end_date, event_id, created_at, import_id';

CheckedTime _checkedTime(
  Map<String, dynamic> r,
  Map<String, String?> fileNames,
) {
  final importId = r['import_id'] as String?;
  return CheckedTime(
    id: r['id'] as String,
    swimmerId: r['swimmer_id'] as String,
    course: r['course'] as String,
    stroke: r['stroke'] as String,
    distance: (r['distance'] as num).toInt(),
    timeCs: (r['time_cs'] as num).toInt(),
    meetName: r['meet_name'] as String? ?? '',
    date: DateTime.parse(r['swim_date'] as String),
    endDate: r['end_date'] == null
        ? null
        : DateTime.parse(r['end_date'] as String),
    importId: importId,
    fileName: importId == null ? null : fileNames[importId],
    checkedOk: r['checked_ok'] == true,
  );
}

/// "Check times" (coach side menu): the club's saved meet times that look
/// wrong, each with what looks wrong and buttons to fix it, delete it, or
/// say it is right. See lib/time_checks.dart for the rules.
class CheckTimesScreen extends StatefulWidget {
  const CheckTimesScreen({super.key, required this.club});
  final Membership club;

  @override
  State<CheckTimesScreen> createState() => _CheckTimesScreenState();
}

class _CheckData {
  _CheckData(this.swimmers, this.results, this.issues, this.canMarkRight);
  final Map<String, Swimmer> swimmers;
  final Map<String, SwimResult> results;
  final List<TimeIssue> issues;

  /// False until the "check_times" database update has been run.
  final bool canMarkRight;
}

class _CheckTimesScreenState extends State<CheckTimesScreen> {
  late Future<_CheckData> _data = _load();

  Future<_CheckData> _load() async {
    final clubId = widget.club.clubId;
    final swimmerRows = await selectAllRows(
      () => db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', clubId)
          .order('id'),
    );
    // checked_ok comes with the "check_times" update; without it, every
    // time that looks wrong is listed.
    var canMarkRight = true;
    List<Map<String, dynamic>> rows;
    try {
      rows = await selectAllRows(
        () => db
            .from('swim_results')
            .select('$_checkColumns, checked_ok')
            .eq('club_id', clubId)
            .order('id'),
      );
    } on PostgrestException {
      canMarkRight = false;
      rows = await selectAllRows(
        () => db
            .from('swim_results')
            .select(_checkColumns)
            .eq('club_id', clubId)
            .order('id'),
      );
    }
    final uploads = await selectAllRows(
      () => db
          .from('result_imports')
          .select('id, file_name')
          .eq('club_id', clubId)
          .order('id'),
    );
    final fileNames = {
      for (final u in uploads) u['id'] as String: u['file_name'] as String?,
    };
    final results = <String, SwimResult>{};
    final times = <CheckedTime>[];
    for (final r in rows) {
      final result = SwimResult.fromRow(r);
      results[result.id] = result;
      times.add(_checkedTime(r, fileNames));
    }
    return _CheckData(
      {for (final r in swimmerRows) r['id'] as String: Swimmer.fromRow(r)},
      results,
      findTimeIssues(times),
      canMarkRight,
    );
  }

  void _refresh() => setState(() => _data = _load());

  Future<void> _edit(_CheckData data, TimeIssue issue) async {
    final result = data.results[issue.time.id];
    final swimmer = data.swimmers[issue.time.swimmerId];
    if (result == null || swimmer == null) return;
    final changed = await openTimeForm(
      context,
      club: widget.club,
      swimmers: [swimmer],
      result: result,
    );
    if (!changed || !mounted) return;
    // A time the coach corrected is off the list: they've checked it.
    // (Nothing to mark when the form deleted it, or before the
    // check_times update is run.)
    if (data.canMarkRight) {
      try {
        await db.rpc(
          'mark_time_checked',
          params: {'p_result_id': issue.time.id},
        );
      } catch (_) {}
    }
    if (mounted) _refresh();
  }

  Future<void> _delete(TimeIssue issue) async {
    final t = issue.time;
    final sure = await confirm(
      context,
      title: 'Delete this time?',
      message:
          '${t.event.label} ${formatSwimTime(t.timeCs)} at '
          '${tidyMeetName(t.meetName)} will be removed. If it was a PB, the '
          'next fastest time becomes the PB.',
      yes: 'Delete',
    );
    if (!sure || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc('delete_swim_result', params: {'p_result_id': t.id}),
      done: 'Time deleted.',
    );
    if (ok && mounted) _refresh();
  }

  Future<void> _markRight(TimeIssue issue) async {
    final ok = await runAction(
      context,
      () => db.rpc('mark_time_checked', params: {'p_result_id': issue.time.id}),
      done: 'Marked as right. It won\'t be listed again.',
    );
    if (ok && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Check times'),
      ),
      body: FutureBuilder<_CheckData>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _refresh);
          }
          return _body(context, data);
        },
      ),
    );
  }

  Widget _body(BuildContext context, _CheckData data) {
    final text = Theme.of(context).textTheme;
    final width = MediaQuery.sizeOf(context).width;
    final side = width > 760 ? (width - 760) / 2 : 0.0;
    final children = <Widget>[
      Text(
        data.issues.isEmpty
            ? 'All saved meet times look right.'
            : '${data.issues.length} '
                  '${data.issues.length == 1 ? 'time looks' : 'times look'} '
                  'wrong. Check each one against the meet results: fix it, '
                  'delete it, or mark it as right.',
        style: text.bodyLarge,
      ),
      const SizedBox(height: 4),
      Text(
        'A time you fix here comes off the list. Times are listed when they are faster than the world record, when '
        'two uploads of the same meet give different times, when one is '
        'much faster than every swim after it, or much slower than the '
        'swimmer\'s best.',
        style: text.bodySmall,
      ),
      if (!data.canMarkRight) ...[
        const SizedBox(height: 8),
        Text(
          '"This time is right" needs the database update that ends in '
          'check_times.sql. Until then, you can fix or delete times.',
          style: text.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.error,
          ),
        ),
      ],
    ];
    TimeProblem? heading;
    for (final issue in data.issues) {
      if (issue.problem != heading) {
        heading = issue.problem;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 20, bottom: 4),
            child: Text(_heading(issue.problem), style: text.titleMedium),
          ),
        );
      }
      children.add(_issueCard(context, data, issue));
    }
    return RefreshIndicator(
      onRefresh: () async => _refresh(),
      child: ListView(
        padding: EdgeInsets.fromLTRB(16 + side, 16, 16 + side, 32),
        children: children,
      ),
    );
  }

  static String _heading(TimeProblem p) => switch (p) {
    TimeProblem.fasterThanWorldRecord => 'Faster than the world record',
    TimeProblem.uploadsDisagree => 'Two uploads of the same meet disagree',
    TimeProblem.muchFasterThanLater => 'Much faster than every later swim',
    TimeProblem.muchSlower => 'Much slower than their best',
  };

  static String _course(String c) => c == 'scm' ? 'SCM' : 'LCM';

  String _reason(TimeIssue issue) {
    final o = issue.other;
    String when(CheckedTime t) =>
        '${tidyMeetName(t.meetName)}, ${formatDateRange(t.date, t.endDate)}';
    return switch (issue.problem) {
      TimeProblem.fasterThanWorldRecord =>
        'No one has ever swum this fast. Maybe the wrong event, course or '
            'swimmer.',
      TimeProblem.uploadsDisagree =>
        o == null
            ? 'Another upload of this meet has a different time.'
            : 'The other upload says ${formatSwimTime(o.timeCs)}'
                  '${o.fileName == null ? '' : ' (${o.fileName})'}.',
      TimeProblem.muchFasterThanLater =>
        o == null
            ? 'Every later swim is much slower.'
            : 'Their best swim after it is ${formatSwimTime(o.timeCs)} '
                  '(${when(o)}).',
      TimeProblem.muchSlower =>
        o == null
            ? 'Much slower than their other times.'
            : 'Their best is ${formatSwimTime(o.timeCs)} (${when(o)}). '
                  'Maybe a relay split or another event.',
    };
  }

  Widget _issueCard(BuildContext context, _CheckData data, TimeIssue issue) {
    final t = issue.time;
    final text = Theme.of(context).textTheme;
    final swimmer = data.swimmers[t.swimmerId];
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              swimmer?.listName ?? 'Swimmer no longer in the club',
              style: text.titleSmall,
            ),
            const SizedBox(height: 2),
            Text(
              '${t.event.label} ${_course(t.course)}  ·  '
              '${formatSwimTime(t.timeCs)}',
              style: text.titleMedium,
            ),
            Text(
              '${tidyMeetName(t.meetName)}, ${formatDateRange(t.date, t.endDate)}'
              '${t.importId == null
                  ? ' (typed in)'
                  : t.fileName == null
                  ? ''
                  : ' (from ${t.fileName})'}',
              style: text.bodySmall,
            ),
            const SizedBox(height: 6),
            Text(_reason(issue), style: text.bodyMedium),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Fix'),
                  onPressed: swimmer == null ? null : () => _edit(data, issue),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                  onPressed: () => _delete(issue),
                ),
                if (data.canMarkRight)
                  TextButton.icon(
                    icon: const Icon(Icons.check),
                    label: const Text('This time is right'),
                    onPressed: () => _markRight(issue),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
