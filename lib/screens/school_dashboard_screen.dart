import 'package:material_ui/material_ui.dart';

import '../club_basics.dart';
import '../settings/settings_button.dart';
import '../club_schools.dart';
import '../dues.dart';
import '../logic.dart';
import '../export/export.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'club_screen.dart';
import 'club_view_screen.dart';

/// One club's numbers on the school dashboard.
class ClubStats {
  ClubStats({
    required this.clubId,
    required this.clubName,
    required this.clubStatus,
    required this.swimmers,
    required this.groups,
    required this.coaches,
    required this.sessions,
    required this.marks,
    required this.attendancePct,
    required this.pbSwims,
    required this.pbSwimmers,
    required this.avgDropPct,
  });

  factory ClubStats.fromRow(Map<String, dynamic> r) => ClubStats(
    clubId: r['club_id'] as String,
    clubName: r['club_name'] as String? ?? '',
    clubStatus: r['club_status'] as String? ?? 'approved',
    swimmers: (r['swimmers'] as num?)?.toInt() ?? 0,
    groups: (r['groups'] as num?)?.toInt() ?? 0,
    coaches: (r['coaches'] as num?)?.toInt() ?? 0,
    sessions: (r['sessions'] as num?)?.toInt() ?? 0,
    marks: (r['marks'] as num?)?.toInt() ?? 0,
    attendancePct: (r['attendance_pct'] as num?)?.toDouble(),
    pbSwims: (r['pb_swims'] as num?)?.toInt() ?? 0,
    pbSwimmers: (r['pb_swimmers'] as num?)?.toInt() ?? 0,
    avgDropPct: (r['avg_drop_pct'] as num?)?.toDouble(),
  );

  final String clubId;
  final String clubName;
  final String clubStatus;
  final int swimmers;
  final int groups;
  final int coaches;
  final int sessions;
  final int marks;
  final double? attendancePct;
  final int pbSwims;
  final int pbSwimmers;
  final double? avgDropPct;
}

/// One club's dues this month on the school dashboard.
class ClubDues {
  ClubDues({
    required this.clubId,
    required this.clubName,
    required this.hasDues,
    required this.owing,
    required this.paid,
    required this.free,
    required this.expected,
    required this.collected,
    this.currency = 'PHP',
  });

  factory ClubDues.fromRow(Map<String, dynamic> r, [String currency = 'PHP']) =>
      ClubDues(
        currency: currency,
        clubId: r['club_id'] as String,
        clubName: r['club_name'] as String? ?? '',
        hasDues: r['has_dues'] == true,
        owing: (r['owing'] as num?)?.toInt() ?? 0,
        paid: (r['paid'] as num?)?.toInt() ?? 0,
        free: (r['free'] as num?)?.toInt() ?? 0,
        expected: (r['expected'] as num?) ?? 0,
        collected: (r['collected'] as num?) ?? 0,
      );

  /// The clubs added together, as a "Total" row.
  factory ClubDues.total(List<ClubDues> clubs) => ClubDues(
    clubId: '',
    clubName: 'Total',
    hasDues: true,
    owing: clubs.fold(0, (a, c) => a + c.owing),
    paid: clubs.fold(0, (a, c) => a + c.paid),
    free: clubs.fold(0, (a, c) => a + c.free),
    expected: clubs.fold<num>(0, (a, c) => a + c.expected),
    collected: clubs.fold<num>(0, (a, c) => a + c.collected),
    currency: {for (final c in clubs) c.currency}.singleOrNull,
  );

  final String clubId;
  final String clubName;
  final bool hasDues;
  final int owing;
  final int paid;
  final int free;
  final num expected;
  final num collected;

  /// Null for a total of clubs with different currencies.
  final String? currency;

  /// "₱3,000", or a dash when it can't be added up.
  String money(num amount) =>
      currency == null ? '–' : formatMoney(amount, currency);

  int? get percent => owing == 0 ? null : (paid * 100 / owing).round();
}

/// All the picked clubs added together. Attendance % and the average drop
/// are weighted by how many marks / PB swims each club has.
ClubStats schoolTotals(List<ClubStats> clubs) {
  int sum(int Function(ClubStats) f) => clubs.fold(0, (a, c) => a + f(c));
  double? weighted(double? Function(ClubStats) v, int Function(ClubStats) w) {
    var total = 0.0;
    var weight = 0;
    for (final c in clubs) {
      final x = v(c);
      if (x == null || w(c) == 0) continue;
      total += x * w(c);
      weight += w(c);
    }
    return weight == 0 ? null : total / weight;
  }

  return ClubStats(
    clubId: '',
    clubName: 'All picked clubs',
    clubStatus: 'approved',
    swimmers: sum((c) => c.swimmers),
    groups: sum((c) => c.groups),
    coaches: sum((c) => c.coaches),
    sessions: sum((c) => c.sessions),
    marks: sum((c) => c.marks),
    attendancePct: weighted((c) => c.attendancePct, (c) => c.marks),
    pbSwims: sum((c) => c.pbSwims),
    pbSwimmers: sum((c) => c.pbSwimmers),
    avgDropPct: weighted((c) => c.avgDropPct, (c) => c.pbSwims),
  );
}

/// The date ranges the dashboard offers.
enum DashboardRange { last30, thisSeason, lastSeason }

/// First and last day of [range], counted from [today].
(DateTime, DateTime) rangeDates(DashboardRange range, DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  return switch (range) {
    DashboardRange.last30 => (day.subtract(const Duration(days: 29)), day),
    DashboardRange.thisSeason => (DateTime(day.year, 1, 1), day),
    DashboardRange.lastSeason => (
      DateTime(day.year - 1, 1, 1),
      DateTime(day.year - 1, 12, 31),
    ),
  };
}

/// The table for an export: header, one row per club, then the total
/// when there is more than one club.
List<List<String>> statsTable(List<ClubStats> clubs) {
  String pct(double? v) => v == null ? '' : v.toStringAsFixed(1);
  List<String> row(ClubStats c) => [
    c.clubName,
    '${c.swimmers}',
    '${c.groups}',
    '${c.coaches}',
    '${c.sessions}',
    pct(c.attendancePct),
    '${c.pbSwims}',
    '${c.pbSwimmers}',
    pct(c.avgDropPct),
  ];
  return [
    [
      'Club',
      'Swimmers',
      'Groups',
      'Coaches',
      'Sessions held',
      'Attendance %',
      'PB swims',
      'Swimmers with a PB',
      'Average PB drop %',
    ],
    for (final c in clubs) row(c),
    if (clubs.length > 1) row(schoolTotals(clubs)),
  ];
}

/// How a range reads on an export, e.g. "1 Jan 2026 to 30 Nov 2026".
String rangeLabel(DateTime from, DateTime to) =>
    '${formatDate(from)} to ${formatDate(to)}';

/// School dashboard: one club, or several side by side.
class SchoolDashboardScreen extends StatefulWidget {
  const SchoolDashboardScreen({
    super.key,
    required this.schoolId,
    required this.schoolName,
  });
  final String schoolId;
  final String schoolName;

  @override
  State<SchoolDashboardScreen> createState() => _SchoolDashboardScreenState();
}

class _SchoolDashboardScreenState extends State<SchoolDashboardScreen> {
  DashboardRange _range = DashboardRange.last30;
  late Future<List<ClubStats>> _stats = _load();
  late Future<List<ClubDues>?> _dues = _loadDues();

  /// This month's dues per club, or null before the dues SQL update.
  Future<List<ClubDues>?> _loadDues() async {
    try {
      final rows = await db.rpc(
        'school_dues_summary',
        params: {
          'p_school_id': widget.schoolId,
          'p_month': dbDate(firstOfMonth(DateTime.now())),
        },
      );
      return await Future.wait([
        for (final r in rows as List)
          ClubBasics.setting
              .load(r['club_id'] as String)
              .then(
                (b) =>
                    ClubDues.fromRow(Map<String, dynamic>.from(r), b.currency),
              ),
      ]);
    } catch (_) {
      return null;
    }
  }

  Set<String>? _picked; // null = all clubs

  /// Clubs whose main organization is another one: look, don't change.
  Set<String> _viewOnly = const {};
  List<ClubStats> _shown = const [];

  Future<void> _export(String how) async {
    if (_shown.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final (from, to) = rangeDates(_range, DateTime.now());
    final table = statsTable(_shown);
    final name =
        '${widget.schoolName} dashboard ${dbDate(from)} to ${dbDate(to)}';
    try {
      if (how == 'excel') {
        await saveTextFile('$name.csv', toCsv(table), 'text/csv;charset=utf-8');
      } else {
        await printHtml(
          printableTable(
            title: '${widget.schoolName}: dashboard',
            subtitle: rangeLabel(from, to),
            rows: table,
            boldLastRow: _shown.length > 1,
          ),
        );
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not export. Please try again.')),
      );
    }
  }

  Future<List<ClubStats>> _load() async {
    final (from, to) = rangeDates(_range, DateTime.now());
    final clubs = await loadSchoolClubs(widget.schoolId);
    _viewOnly = {
      for (final c in clubs)
        if (c['view_only'] == true) c['id'] as String,
    };
    final rows = await db.rpc(
      'school_club_stats',
      params: {
        'p_school_id': widget.schoolId,
        'p_from': dbDate(from),
        'p_to': dbDate(to),
      },
    );
    return [for (final r in rows as List) ClubStats.fromRow(r)];
  }

  void _reload() => setState(() {
    _stats = _load();
    _dues = _loadDues();
  });

  String _pct(double? v) => v == null ? '–' : '${v.toStringAsFixed(1)}%';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.schoolName}: dashboard'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Export',
            icon: const Icon(Icons.download),
            onSelected: _export,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'excel',
                child: Text('Download for Excel (.csv)'),
              ),
              PopupMenuItem(value: 'pdf', child: Text('Print or save as PDF')),
            ],
          ),
          const TopBarEnd(),
        ],
      ),
      body: FutureBuilder<List<ClubStats>>(
        future: _stats,
        builder: (context, snapshot) {
          final all = snapshot.data;
          if (all == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          final picked = _picked ?? {for (final c in all) c.clubId};
          final shown = [
            for (final c in all)
              if (picked.contains(c.clubId)) c,
          ];
          _shown = shown;
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SegmentedButton<DashboardRange>(
                  segments: const [
                    ButtonSegment(
                      value: DashboardRange.last30,
                      label: Text('Last 30 days'),
                    ),
                    ButtonSegment(
                      value: DashboardRange.thisSeason,
                      label: Text('This season'),
                    ),
                    ButtonSegment(
                      value: DashboardRange.lastSeason,
                      label: Text('Last season'),
                    ),
                  ],
                  selected: {_range},
                  onSelectionChanged: (v) {
                    _range = v.first;
                    _reload();
                  },
                ),
                const SizedBox(height: 12),
                Text('Clubs', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final c in all)
                      FilterChip(
                        label: Text(c.clubName),
                        selected: picked.contains(c.clubId),
                        onSelected: (on) => setState(() {
                          final next = {...picked};
                          on ? next.add(c.clubId) : next.remove(c.clubId);
                          _picked = next;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (all.isEmpty)
                  const Text('No clubs in this school yet.')
                else if (shown.isEmpty)
                  const Text('Pick at least one club.')
                else if (shown.length == 1)
                  _oneClub(context, shown.first)
                else
                  _compare(context, shown),
                const SizedBox(height: 12),
                _duesSection(context, picked),
                const SizedBox(height: 12),
                Text(
                  'Attendance: Present and Competition count as 1, Late, '
                  'Early-Up and DNF as each club sets it (usually half); '
                  'Excused is left out. A PB swim '
                  'is a swim faster than that swimmer\'s best before it.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// "Dues this month": paid / owing and the money for each picked club
  /// that tracks dues, with a total when there is more than one.
  Widget _duesSection(BuildContext context, Set<String> picked) {
    return FutureBuilder<List<ClubDues>?>(
      future: _dues,
      builder: (context, snapshot) {
        final all = snapshot.data;
        if (all == null) return const SizedBox.shrink();
        final clubs = [
          for (final c in all)
            if (c.hasDues && picked.contains(c.clubId)) c,
        ];
        final text = Theme.of(context).textTheme;
        final total = ClubDues.total(clubs);
        DataRow line(ClubDues c, {bool bold = false}) {
          Text t(String v) => Text(
            v,
            style: bold ? const TextStyle(fontWeight: FontWeight.w600) : null,
          );
          return DataRow(
            cells: [
              DataCell(t(c.clubName)),
              DataCell(t('${c.paid} of ${c.owing}')),
              DataCell(t(c.percent == null ? '–' : '${c.percent}%')),
              DataCell(t('${c.free}')),
              DataCell(t(c.money(c.collected))),
              DataCell(t(c.money(c.expected))),
            ],
          );
        }

        return Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Payment summary  ·  ${monthLabel(DateTime.now())}',
                    style: text.titleMedium,
                  ),
                ),
                if (clubs.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text('None of these clubs tracks monthly dues yet.'),
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 20,
                      columns: const [
                        DataColumn(label: Text('Club')),
                        DataColumn(label: Text('Paid')),
                        DataColumn(label: Text('%'), numeric: true),
                        DataColumn(label: Text('Free'), numeric: true),
                        DataColumn(label: Text('Collected'), numeric: true),
                        DataColumn(label: Text('Expected'), numeric: true),
                      ],
                      rows: [
                        for (final c in clubs) line(c),
                        if (clubs.length > 1) line(total, bold: true),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _oneClub(BuildContext context, ClubStats c) {
    Widget row(String label, String value) => ListTile(
      dense: true,
      title: Text(label),
      trailing: Text(value, style: Theme.of(context).textTheme.titleMedium),
    );
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text(
              c.clubName,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            trailing: FilledButton.tonal(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => _viewOnly.contains(c.clubId)
                      ? ClubViewScreen(
                          clubId: c.clubId,
                          clubName: c.clubName,
                          clubStatus: c.clubStatus,
                        )
                      : ClubScreen(
                          club: Membership.fromRow({
                            'role': 'head_coach',
                            'clubs': {
                              'id': c.clubId,
                              'name': c.clubName,
                              'status': c.clubStatus,
                            },
                          }),
                        ),
                ),
              ),
              child: Text(
                _viewOnly.contains(c.clubId) ? 'View club' : 'Open club',
              ),
            ),
          ),
          const Divider(height: 1),
          row('Swimmers', '${c.swimmers}'),
          row('Groups', '${c.groups}'),
          row('Coaches', '${c.coaches}'),
          row('Sessions held', '${c.sessions}'),
          row('Attendance', _pct(c.attendancePct)),
          row('PB swims', '${c.pbSwims}'),
          row('Swimmers with a PB', '${c.pbSwimmers}'),
          row('Average PB drop', _pct(c.avgDropPct)),
        ],
      ),
    );
  }

  Widget _compare(BuildContext context, List<ClubStats> clubs) {
    final total = schoolTotals(clubs);
    DataRow line(ClubStats c, {bool bold = false}) {
      Text t(String s) => Text(
        s,
        style: bold ? const TextStyle(fontWeight: FontWeight.w600) : null,
      );
      return DataRow(
        cells: [
          DataCell(t(c.clubName)),
          DataCell(t('${c.swimmers}')),
          DataCell(t('${c.groups}')),
          DataCell(t('${c.coaches}')),
          DataCell(t('${c.sessions}')),
          DataCell(t(_pct(c.attendancePct))),
          DataCell(t('${c.pbSwims}')),
          DataCell(t('${c.pbSwimmers}')),
          DataCell(t(_pct(c.avgDropPct))),
        ],
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 20,
        columns: const [
          DataColumn(label: Text('Club')),
          DataColumn(label: Text('Swimmers'), numeric: true),
          DataColumn(label: Text('Groups'), numeric: true),
          DataColumn(label: Text('Coaches'), numeric: true),
          DataColumn(label: Text('Sessions'), numeric: true),
          DataColumn(label: Text('Attendance'), numeric: true),
          DataColumn(label: Text('PB swims'), numeric: true),
          DataColumn(label: Text('With a PB'), numeric: true),
          DataColumn(label: Text('Avg drop'), numeric: true),
        ],
        rows: [for (final c in clubs) line(c), line(total, bold: true)],
      ),
    );
  }
}
