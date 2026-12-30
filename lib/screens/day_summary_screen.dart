import 'package:material_ui/material_ui.dart';

import '../attendance_rules.dart';
import '../brand/brand_colors.dart';
import '../day_summary.dart';
import '../inactive.dart';
import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/playday_race.dart' show loadTrainingElsewhere;
import 'athlete_attendance_screen.dart';
import 'today_tab.dart' show loadOverview;

/// "Who trained": everyone who came to training on one day, by group. Opens
/// on today; the arrows and the date go to any other day. Opened from the
/// attendance summary card and from the coach's side menu.
class DaySummaryScreen extends StatefulWidget {
  const DaySummaryScreen({super.key, required this.club});
  final Membership club;

  @override
  State<DaySummaryScreen> createState() => _DaySummaryScreenState();
}

class _DaySummaryScreenState extends State<DaySummaryScreen> {
  DateTime _day = dateOnly();
  late Future<DaySummary> _data = _load();

  Future<DaySummary> _load() async {
    await AttendanceRules.ready();
    final clubId = widget.club.clubId;
    final sessions = await loadOverview(clubId, _day, _day);
    final ids = [for (final s in sessions) s.sessionId];
    if (ids.isEmpty) return DaySummary(sessions, const [], const {});
    final (marks, swimmers, elsewhere, breaks) = await (
      selectAllRows(
        () => db
            .from('attendance')
            .select('id, session_id, swimmer_id, status, excuse_reason')
            .eq('club_id', clubId)
            .inFilter('session_id', ids)
            .order('id'),
      ),
      // Also those who have left since: they may have trained that day.
      selectAllRows(
        () => db
            .from('swimmers')
            .select(swimmerColumns)
            .eq('club_id', clubId)
            .order('id'),
      ),
      loadTrainingElsewhere(clubId),
      loadBreaks(clubId),
    ).wait;
    return DaySummary(
      sessions,
      [
        for (final m in marks)
          (
            sessionId: m['session_id'] as String,
            swimmerId: m['swimmer_id'] as String,
            status: m['status'] as String,
            excuseReason: m['excuse_reason'] as String?,
          ),
      ],
      {for (final r in swimmers) r['id'] as String: Swimmer.fromRow(r)},
      elsewhere: elsewhere ?? const {},
      inactive: {
        for (final r in swimmers)
          if (breaks?.leavesOut(r['id'] as String, _day) ?? false)
            r['id'] as String,
      },
    );
  }

  void _reload() => setState(() {
    _data = _load();
  });

  void _show(DateTime day) {
    _day = dateOnly(day);
    _reload();
  }

  Future<void> _pickDay() async {
    final today = dateOnly();
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(today.year - 1, 1, 1),
      lastDate: today,
      helpText: 'Who trained on which day?',
    );
    if (day != null && mounted) _show(day);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Who trained'),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        child: FutureBuilder<DaySummary>(
          future: _data,
          builder: (context, snapshot) {
            final loading = snapshot.connectionState != ConnectionState.done;
            return RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _dayRow(),
                  const SizedBox(height: 8),
                  if (loading || snapshot.hasError)
                    LoadState(
                      error: loading ? null : snapshot.error,
                      onRetry: _reload,
                    )
                  else
                    ..._summary(snapshot.requireData),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// The day, which opens a calendar, between arrows to the days beside it.
  Widget _dayRow() {
    final today = dateOnly();
    final first = DateTime(today.year - 1, 1, 1);
    DateTime beside(int days) =>
        DateTime(_day.year, _day.month, _day.day + days);
    return Row(
      children: [
        IconButton(
          tooltip: 'Day before',
          constraints: const BoxConstraints(
            minWidth: tapHeight,
            minHeight: tapHeight,
          ),
          icon: const Icon(Icons.chevron_left),
          onPressed: _day.isAfter(first) ? () => _show(beside(-1)) : null,
        ),
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(tapHeight, tapHeight),
            ),
            onPressed: _pickDay,
            icon: const Icon(Icons.calendar_month, size: 20),
            label: Text(
              [
                if (_day == today) 'Today, ',
                formatDayShort(_day),
                if (_day.year != today.year) ' ${_day.year}',
              ].join(),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Day after',
          constraints: const BoxConstraints(
            minWidth: tapHeight,
            minHeight: tapHeight,
          ),
          icon: const Icon(Icons.chevron_right),
          onPressed: _day.isBefore(today) ? () => _show(beside(1)) : null,
        ),
      ],
    );
  }

  List<Widget> _summary(DaySummary day) {
    if (day.groups.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('No training on this day.'),
        ),
      ];
    }
    return [
      if (!day.isEmpty) _total(day),
      for (final g in day.groups) ...[
        const SizedBox(height: 16),
        _groupCard(g),
      ],
    ];
  }

  Widget _total(DaySummary day) {
    final n = day.count(DayResult.trained);
    final meet = day.count(DayResult.atMeet);
    final missed = day.count(DayResult.missed);
    return HeroCard(
      title: 'Trained',
      children: [
        Text(
          '$n ${n == 1 ? 'swimmer' : 'swimmers'}',
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(color: BrandColors.white, fontWeight: FontWeight.w700),
        ),
        if (meet + missed > 0)
          Text(
            [
              if (missed > 0) '$missed didn\'t train',
              if (meet > 0) '$meet at a meet',
            ].join(', '),
          ),
      ],
    );
  }

  Widget _groupCard(DayGroup g) {
    final trained = g.of(DayResult.trained);
    final twice = g.sessions.where((s) => !s.cancelled).length > 1;
    return TitledCard(
      title: g.first.groupName,
      icon: LevelBadge(
        level: g.first.groupLevel,
        colour: g.first.groupColour,
        radius: 16,
      ),
      action: g.swimmers.isEmpty
          ? null
          : Text(
              '${trained.length} trained',
              style: Theme.of(context).textTheme.titleSmall,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 4),
          for (final s in g.sessions) _sessionLine(s),
          if (trained.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Divider(height: 1),
            LinedRows(rows: [for (final s in trained) _swimmer(s, twice)]),
          ],
          _others('At a meet', g.of(DayResult.atMeet), twice),
          _others('Didn\'t train', g.of(DayResult.missed), twice),
          // Not in the totals, but coaches can still see who was there.
          _others('Trains with another club', g.elsewhere, twice),
          _others('Inactive', g.inactive, twice),
        ],
      ),
    );
  }

  /// "4:00-5:30 PM, Main pool", and why there are no names under it.
  Widget _sessionLine(SessionOverview s) {
    final c = BrandPalette.of(context);
    final problem = s.cancelled
        ? (s.note == null ? 'Cancelled' : 'Cancelled: ${s.note}')
        : s.isMarked
        ? null
        : 'Attendance not taken';
    return Text.rich(
      TextSpan(
        text: [timeRange(s.start, s.end), ?s.label, ?s.venue].join(', '),
        children: [
          if (problem != null)
            TextSpan(
              text: '\n$problem',
              style: TextStyle(color: c.dangerText),
            ),
        ],
      ),
      style: quietText(context),
    );
  }

  /// A closed list, so the page is first about who trained.
  Widget _others(String title, List<DaySwimmer> list, bool twice) =>
      list.isEmpty
      ? const SizedBox.shrink()
      : ExpansionTile(
          // Opens closed again on another day.
          key: ValueKey('$_day $title'),
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(
            '$title (${list.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          children: [
            LinedRows(rows: [for (final s in list) _swimmer(s, twice)]),
          ],
        );

  Widget _swimmer(DaySwimmer s, bool twice) {
    // Plain "Present" says nothing new in a list of who trained.
    final plain = !twice && s.marks.every((m) => m.$2.status == 'present');
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AthleteAttendanceScreen(
            club: widget.club,
            swimmerId: s.swimmer.id,
            name: s.swimmer.displayName,
          ),
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: tapHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.swimmer.listName,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    if (!plain)
                      Text(s.details(times: twice), style: quietText(context)),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 22,
                color: BrandPalette.of(context).secondaryText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
