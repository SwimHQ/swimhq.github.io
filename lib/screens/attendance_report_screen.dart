import '../settings/settings_button.dart';

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../attendance_report.dart';
import '../brand/brand_colors.dart';
import '../club_logo/club_logo.dart';
import '../export/export.dart';
import '../inactive.dart';
import '../logic.dart';
import '../models.dart';
import '../report_templates.dart';
import '../widgets/common.dart';
import '../widgets/own_template_button.dart';
import '../widgets/place_badge.dart';
import '../widgets/playday_race.dart' show loadTrainingElsewhere;

/// The coach's Attendance report: pick a range of months (and groups),
/// then save it as a PDF or download it for Excel. One page per month plus
/// an Overall page, each ranking swimmers by training sessions attended, with
/// venue, Late and Early-Up columns.
class AttendanceReportScreen extends StatefulWidget {
  const AttendanceReportScreen({super.key, required this.club});
  final Membership club;

  @override
  State<AttendanceReportScreen> createState() => _AttendanceReportScreenState();
}

class _AttendanceReportScreenState extends State<AttendanceReportScreen> {
  static const _monthsToPick = 24;

  /// 0 = this month, 1 = last month... Defaults to the last 3 months.
  int _fromBack = 2;
  int _toBack = 0;

  /// Groups picked. Empty = whole club (groups left out of attendance
  /// rankings, like Alumni, stay out).
  final Set<String> _groups = {};
  late Future<List<Group>> _groupList = _loadGroups();
  Future<List<ReportMark>>? _marks;
  int _page = 0;

  late final _teamName = TextEditingController(text: widget.club.clubName);
  Uint8List? _logo;
  Uint8List? _schoolLogo;

  @override
  void initState() {
    super.initState();
    _marks = _loadMarks();
    _loadLogos();
  }

  @override
  void dispose() {
    _teamName.dispose();
    super.dispose();
  }

  Future<void> _loadLogos() async {
    final logos = await ClubLogos.forReports(widget.club.clubId);
    _logo = logos.club;
    _schoolLogo = logos.school;
    if (mounted) setState(() {});
  }

  Future<List<Group>> _loadGroups() async {
    final rows = await db
        .from('groups')
        .select()
        .eq('club_id', widget.club.clubId);
    return sortGroups([for (final r in rows) Group.fromRow(r)]);
  }

  DateTime _month(int back) => dashboardMonth(back).$1;

  /// Reads the marks in three quick steps instead of one big joined query
  /// (a whole year in one query timed out): the sessions in the range,
  /// then their marks a few sessions at a time, then the swimmers' names.
  Future<List<ReportMark>> _loadMarks() async {
    final from = _month(_fromBack);
    final to = dashboardMonth(_toBack).$2;
    final clubId = widget.club.clubId;
    final sessions = await selectAllRows(
      () => db
          .from('sessions')
          .select('id, session_date, venue, group_id, weekly_session_id')
          .eq('club_id', clubId)
          .gte('session_date', dbDate(from))
          .lte('session_date', dbDate(to))
          .order('id'),
    );
    // Weekly sessions that are (or were) for some swimmers only: their
    // sessions between those days are extra, so they count as half.
    final extraLines = {
      for (final w in await selectAllRows(
        () => db
            .from('weekly_sessions')
            .select('id, selected_from, selected_until')
            .eq('club_id', clubId)
            .not('selected_from', 'is', null)
            .order('id'),
      ))
        w['id']: w,
    };
    final byId = {
      for (final s in sessions)
        s['id'] as String: {
          ...s,
          'is_extra': isExtraDay(
            s['session_date'] as String,
            extraLines[s['weekly_session_id']],
          ),
        },
    };
    final ids = byId.keys.toList();
    const chunk = 25; // ~25 sessions x ~40 swimmers stays under 1000 rows
    final batches = [
      for (var i = 0; i < ids.length; i += chunk)
        ids.sublist(i, i + chunk > ids.length ? ids.length : i + chunk),
    ];
    final marks = <Map<String, dynamic>>[];
    // A few batches at a time, so it's quick without flooding the server.
    for (var i = 0; i < batches.length; i += 6) {
      final results = await Future.wait([
        for (final b in batches.skip(i).take(6))
          selectAllRows(
            () => db
                .from('attendance')
                .select('id, session_id, swimmer_id, status')
                .eq('club_id', clubId)
                .inFilter('session_id', b)
                .order('id'),
          ),
      ]);
      for (final r in results) {
        marks.addAll(r);
      }
    }
    final swimmers = await selectAllRows(
      () => db
          .from('swimmers')
          .select('id, first_name, last_name')
          .eq('club_id', clubId)
          .order('id'),
    );
    final names = {for (final s in swimmers) s['id'] as String: s};
    // Swimmers who train with another club aren't in the report.
    final elsewhere = await loadTrainingElsewhere(clubId) ?? const <String>{};
    final breaks = await loadBreaks(clubId);
    final all = [
      for (final m in marks)
        if (!elsewhere.contains(m['swimmer_id']))
          ?ReportMark.fromRow({
            ...m,
            'sessions': byId[m['session_id']],
            'swimmers': names[m['swimmer_id']],
          }),
    ];
    // Days a swimmer was inactive don't count.
    return [
      for (final m in all)
        if (breaks == null || !breaks.leavesOut(m.swimmerId, m.date)) m,
    ];
  }

  void _reload() => setState(() {
    _page = 0;
    _marks = _loadMarks();
  });

  /// Only the picked groups' sessions; whole club leaves out groups ticked
  /// "Leave out of rankings".
  List<ReportMark> _filter(List<ReportMark> marks, List<Group> groups) {
    if (_groups.isEmpty) {
      final leftOut = {
        for (final g in groups)
          if (g.leftOutOfAttendance) g.id,
      };
      return [
        for (final m in marks)
          if (!leftOut.contains(m.groupId)) m,
      ];
    }
    return [
      for (final m in marks)
        if (_groups.contains(m.groupId)) m,
    ];
  }

  AttendanceReport _report(List<ReportMark> marks, List<Group> groups) =>
      AttendanceReport(
        teamName: _teamName.text.trim().isEmpty
            ? widget.club.clubName
            : _teamName.text.trim(),
        from: _month(_fromBack),
        to: _month(_toBack),
        marks: _filter(marks, groups),
        groupsLabel: _groups.isEmpty
            ? null
            : [
                for (final g in groups)
                  if (_groups.contains(g.id)) g.name,
              ].join(' + '),
        logo: _logo,
        schoolLogo: _schoolLogo,
      );

  Future<void> _save(AttendanceReport report, String how) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (how == 'excel') {
        await saveTextFile(
          '${report.fileName}.csv',
          report.toCsv(),
          'text/csv;charset=utf-8',
        );
      } else {
        await printHtml(report.toHtml());
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not save the report. Please try again.'),
        ),
      );
    }
  }

  Widget _monthPicker(String label, int value, ValueChanged<int> onChanged) =>
      Expanded(
        child: DropdownButtonFormField<int>(
          isExpanded: true,
          initialValue: value,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (var i = 0; i < _monthsToPick; i++)
              DropdownMenuItem(value: i, child: Text(monthLabel(_month(i)))),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Attendance report'),
      ),
      body: FutureBuilder<List<Group>>(
        future: _groupList,
        builder: (context, snapshot) {
          final groups = snapshot.data;
          if (groups == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _groupList = _loadGroups()),
            );
          }
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'A page for each month and an Overall page: every '
                    'swimmer ranked by the training sessions they came to, where '
                    'they trained (venue) and how often they were Late or '
                    'Early-Up. Save it as a PDF to print or share, or '
                    'download it for Excel. Swimmers marked as training with '
                    'another club are left out, and so are the days a swimmer '
                    'was inactive.',
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _monthPicker('From', _fromBack, (v) {
                        _fromBack = v;
                        // "To" can't be before "From".
                        if (_toBack > v) _toBack = v;
                        _reload();
                      }),
                      const SizedBox(width: 12),
                      _monthPicker('To', _toBack, (v) {
                        _toBack = v;
                        if (_fromBack < v) _fromBack = v;
                        _reload();
                      }),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _teamName,
                    decoration: const InputDecoration(
                      labelText: 'Team name on the report',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (groups.length > 1) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Groups (tap to pick one or more)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        FilterChip(
                          label: const Text('Whole club'),
                          selected: _groups.isEmpty,
                          onSelected: (_) => setState(() {
                            _groups.clear();
                            _page = 0;
                          }),
                        ),
                        for (final g in groups)
                          FilterChip(
                            label: Text(g.name),
                            selected: _groups.contains(g.id),
                            onSelected: (on) => setState(() {
                              on ? _groups.add(g.id) : _groups.remove(g.id);
                              _page = 0;
                            }),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  FutureBuilder<List<ReportMark>>(
                    future: _marks,
                    builder: (context, snap) {
                      final marks = snap.data;
                      if (marks == null ||
                          snap.connectionState == ConnectionState.waiting) {
                        return LoadState(error: snap.error, onRetry: _reload);
                      }
                      return _preview(_report(marks, groups));
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _preview(AttendanceReport report) {
    if (report.pages.isEmpty) {
      return const Text('No attendance taken in these months.');
    }
    final page = report.pages[_page.clamp(0, report.pages.length - 1)];
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => _save(report, 'pdf'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Save as PDF'),
            ),
            OutlinedButton.icon(
              onPressed: canExport ? () => _save(report, 'excel') : null,
              icon: const Icon(Icons.table_view_outlined),
              label: const Text('Download for Excel'),
            ),
            OwnTemplateButton(
              clubId: widget.club.clubId,
              kind: TemplateKind.attendance,
              fileName: '${report.fileName}.docx',
              fill: (template) =>
                  fillAttendanceTemplate(template, report, DateTime.now()),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Preview', style: text.titleMedium),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (i, p) in report.pages.indexed)
              ChoiceChip(
                label: Text(p.title.replaceFirst('Overall: ', 'Overall ')),
                selected: page == p,
                onSelected: (_) => setState(() => _page = i),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${page.title}  |  ${page.sessions} training '
          '${page.sessions == 1 ? 'session' : 'sessions'}  ·  '
          '${page.rows.length} swimmers',
          style: text.titleSmall,
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 36,
            dataRowMinHeight: 32,
            dataRowMaxHeight: 40,
            columnSpacing: 16,
            columns: [
              const DataColumn(label: Text('Rank'), numeric: true),
              const DataColumn(label: Text('Swimmer')),
              const DataColumn(label: Text('%'), numeric: true),
              const DataColumn(label: Text('Total')),
              for (final v in page.venues)
                DataColumn(label: Text(v), numeric: true),
              const DataColumn(label: Text('Late'), numeric: true),
              const DataColumn(label: Text('Early Up'), numeric: true),
            ],
            rows: [
              for (final r in page.rows)
                DataRow(
                  cells: [
                    DataCell(
                      BrandColors.medal(r.rank) == null
                          ? Text(r.rankLabel)
                          : PlaceBadge(r.rank, radius: 12),
                    ),
                    DataCell(Text(r.name)),
                    DataCell(Text('${r.percent}%')),
                    DataCell(Text(r.total)),
                    for (final n in r.byVenue) DataCell(Text('$n')),
                    DataCell(_highlight(r.late, const Color(0xFFF6C445))),
                    DataCell(_highlight(r.earlyUp, const Color(0xFF7FB0FF))),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(AttendanceReport.note, style: text.bodySmall),
      ],
    );
  }

  /// Late / Early Up numbers above 0 get a coloured box, like the PDF.
  Widget _highlight(int n, Color colour) => n == 0
      ? const Text('0')
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: colour,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            '$n',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Color(0xFF0B1220),
            ),
          ),
        );
}
