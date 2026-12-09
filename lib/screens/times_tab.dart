import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'import_results_screen.dart';
import 'team_bests_screen.dart';
import 'leaderboards_screen.dart';
import 'meet_report_screen.dart';
import 'team_records_screen.dart';
import 'time_form.dart';
import 'time_standards_screen.dart';

/// The coach's Times tab: add a time for any swimmer, open Team Rankings,
/// upload a Hy-Tek results PDF (and undo an upload), and see (and fix)
/// the times added most recently. The Hall of Fame has its own button.
/// Meet report (or tapping an upload) makes a meet's Team Performance
/// Report to download as Word or PDF.
/// Times typed in by parents (unofficial) are listed for the coach to
/// check and make official, or delete.
class TimesTab extends StatefulWidget {
  const TimesTab({super.key, required this.club});
  final Membership club;

  @override
  State<TimesTab> createState() => _TimesTabState();
}

class _TimesData {
  _TimesData(this.swimmers, this.recent, this.uploads, this.unofficial);
  final List<Swimmer> swimmers; // active swimmers, by name
  final List<SwimResult> recent; // newest first
  final List<SwimResult> unofficial; // parent-entered, newest first
  final List<Map<String, dynamic>> uploads; // newest first

  Swimmer? swimmer(String id) {
    for (final s in swimmers) {
      if (s.id == id) return s;
    }
    return null;
  }
}

class _TimesTabState extends State<TimesTab> {
  late Future<_TimesData> _data = _load();

  /// Recently added shows 5 times until the coach asks for more.
  bool _showAllRecent = false;

  Future<_TimesData> _load() async {
    final clubId = widget.club.clubId;
    final results = await Future.wait([
      db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', clubId)
          .eq('status', 'active')
          .order('last_name')
          .order('first_name'),
      db
          .from('swim_results')
          .select(swimResultColumns)
          .eq('club_id', clubId)
          .order('created_at', ascending: false)
          .limit(30),
      db
          .from('result_imports')
          .select(
            'id, meet_name, swim_date, end_date, file_name, added_count, '
            'relay_count, created_at',
          )
          .eq('club_id', clubId)
          .order('created_at', ascending: false)
          .limit(5),
      db
          .from('unofficial_times')
          .select(unofficialTimeColumns)
          .eq('club_id', clubId)
          .order('created_at', ascending: false)
          .limit(100),
    ]);
    return _TimesData(
      [for (final r in results[0]) Swimmer.fromRow(r)]..sort(compareSwimmers),
      [for (final r in results[1]) SwimResult.fromRow(r)],
      results[2],
      [for (final r in results[3]) SwimResult.fromUnofficialRow(r)],
    );
  }

  Future<void> _upload() async {
    if (await uploadHytekResults(context, widget.club) && mounted) {
      _refresh();
    }
  }

  Future<void> _undo(Map<String, dynamic> upload) async {
    final count = upload['added_count'] as int? ?? 0;
    final sure = await confirm(
      context,
      title: 'Undo this upload?',
      message:
          'This removes the $count ${count == 1 ? 'time' : 'times'} '
          '(and any relays) saved from ${tidyMeetName(upload['meet_name'] as String? ?? '')}. Times typed '
          'in by hand stay.',
      yes: 'Undo upload',
    );
    if (!sure || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc('undo_result_import', params: {'p_import_id': upload['id']}),
      done: 'Upload undone.',
    );
    if (ok && mounted) _refresh();
  }

  void _refresh() => setState(() => _data = _load());

  void _openReport([ReportMeet? meet]) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MeetReportScreen(club: widget.club, meet: meet),
    ),
  );

  static double _sideSpace(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return width > 760 ? (width - 760) / 2 : 0;
  }

  Future<void> _open(_TimesData data, {SwimResult? result}) async {
    final swimmers = result == null
        ? data.swimmers
        : [?data.swimmer(result.swimmerId)];
    if (swimmers.isEmpty) return;
    final changed = await openTimeForm(
      context,
      club: widget.club,
      swimmers: swimmers,
      result: result,
    );
    if (changed && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_TimesData>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return LoadState(error: snapshot.error, onRetry: _refresh);
        }
        final text = Theme.of(context).textTheme;
        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            // On a wide screen, keep the list (and the times on the right)
            // in a readable column instead of across the whole window.
            padding: EdgeInsets.only(
              bottom: 24,
              left: _sideSpace(context),
              right: _sideSpace(context),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _upload,
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Upload Hy-Tek results'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: data.swimmers.isEmpty
                          ? null
                          : () => _open(data),
                      icon: const Icon(Icons.add),
                      label: const Text('Add a time'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TeamBestsScreen(club: widget.club),
                        ),
                      ),
                      icon: const Icon(Icons.leaderboard_outlined),
                      label: const Text('Team Rankings'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TeamRecordsScreen(club: widget.club),
                        ),
                      ),
                      icon: const Icon(Icons.emoji_events_outlined),
                      label: const Text('Hall of Fame'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => LeaderboardsScreen(club: widget.club),
                        ),
                      ),
                      icon: const Icon(Icons.military_tech_outlined),
                      label: const Text('Leaderboards'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openReport(),
                      icon: const Icon(Icons.summarize_outlined),
                      label: const Text('Meet report'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              TimeStandardsScreen(club: widget.club),
                        ),
                      ),
                      icon: const Icon(Icons.flag_outlined),
                      label: const Text('Time standards'),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Upload a Hy-Tek Meet Manager results PDF to save a whole '
                  'meet at once. To see or fix all of one swimmer\'s times, '
                  'open them from Groups.',
                ),
              ),
              if (data.uploads.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text('Recent uploads', style: text.titleMedium),
                ),
                for (final u in data.uploads)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.picture_as_pdf_outlined),
                    title: Text(tidyMeetName(u['meet_name'] as String)),
                    subtitle: Text(
                      '${formatDateRange(DateTime.parse(u['swim_date'] as String), u['end_date'] == null ? null : DateTime.parse(u['end_date'] as String))}'
                      '  ·  ${u['added_count']} times'
                      '${(u['relay_count'] as int? ?? 0) > 0 ? ', ${u['relay_count']} relays' : ''}'
                      '${u['file_name'] == null ? '' : '  ·  ${u['file_name']}'}',
                    ),
                    trailing: TextButton(
                      onPressed: () => _undo(u),
                      child: const Text('Undo'),
                    ),
                    // Tap an upload for its Meet report (Word or PDF).
                    onTap: () => _openReport(ReportMeet.fromUpload(u)),
                  ),
              ],
              if (data.unofficial.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(
                    'Parent-entered times (${data.unofficial.length})',
                    style: text.titleMedium,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 2, 16, 4),
                  child: Text(
                    'Unofficial until a coach makes them official. Tap one '
                    'to check it.',
                  ),
                ),
                for (final r in data.unofficial)
                  ListTile(
                    dense: true,
                    title: Text(
                      '${data.swimmer(r.swimmerId)?.fullName ?? 'Swimmer who left'}'
                      '  ·  ${r.event.label} ${r.course.toUpperCase()}',
                    ),
                    subtitle: Text(
                      '${tidyMeetName(r.meetName)}  ·  ${formatDate(r.date)}'
                      '  ·  by ${r.enteredByName ?? 'a parent'}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const UnofficialTag(),
                        const SizedBox(width: 8),
                        Text(
                          formatSwimTime(r.timeCs),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    onTap: data.swimmer(r.swimmerId) == null
                        ? null
                        : () => _open(data, result: r),
                  ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text('Recently added', style: text.titleMedium),
              ),
              if (data.recent.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Text('No times added yet.'),
                ),
              for (final r
                  in _showAllRecent ? data.recent : data.recent.take(5))
                ListTile(
                  dense: true,
                  title: Text(
                    '${data.swimmer(r.swimmerId)?.listName ?? 'Swimmer who left'}'
                    '  ·  ${r.event.label} ${r.course.toUpperCase()}',
                  ),
                  subtitle: Text(
                    '${tidyMeetName(r.meetName)}  ·  ${formatDateRange(r.date, r.endDate)}',
                  ),
                  trailing: Text(
                    formatSwimTime(r.timeCs),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  onTap: data.swimmer(r.swimmerId) == null
                      ? null
                      : () => _open(data, result: r),
                ),
              if (!_showAllRecent && data.recent.length > 5)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() => _showAllRecent = true),
                      child: Text('Show all ${data.recent.length}'),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
