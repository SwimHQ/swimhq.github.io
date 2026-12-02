import 'package:material_ui/material_ui.dart';

import '../export/export.dart';
import '../export/report_doc.dart';
import '../logic.dart';
import '../meet_report.dart';
import '../models.dart';
import '../widgets/common.dart';

/// A meet the report can be made for (one Hy-Tek or Drive upload).
class ReportMeet {
  ReportMeet(this.meetName, this.start, this.end);

  factory ReportMeet.fromUpload(Map<String, dynamic> row) => ReportMeet(
    row['meet_name'] as String? ?? '',
    DateTime.parse(row['swim_date'] as String),
    row['end_date'] == null ? null : DateTime.parse(row['end_date'] as String),
  );

  final String meetName; // as saved
  final DateTime start;
  final DateTime? end;

  String get key =>
      '$meetName|${dbDate(start)}|${end == null ? '' : dbDate(end!)}';
  String get label =>
      '${tidyMeetName(meetName)}  ·  ${formatDateRange(start, end)}';
}

/// The coach's Meet report: pick a meet, then download its Team
/// Performance Report (medal tally, most improved, every swim) as a Word
/// file to add a logo or change the header and footer, or as a PDF.
class MeetReportScreen extends StatefulWidget {
  const MeetReportScreen({super.key, required this.club, this.meet});
  final Membership club;
  final ReportMeet? meet;

  @override
  State<MeetReportScreen> createState() => _MeetReportScreenState();
}

class _MeetReportScreenState extends State<MeetReportScreen> {
  late Future<List<ReportMeet>> _meets = _loadMeets();
  ReportMeet? _meet;
  Future<List<ReportSwim>>? _swims;

  late final _teamName = TextEditingController(text: widget.club.clubName);
  final _shortName = TextEditingController();
  final _boysOverall = TextEditingController();
  final _girlsOverall = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.meet != null) _pick(widget.meet!);
    _loadShortName();
  }

  /// The club's first team abbreviation (e.g. XSSC), for the titles.
  Future<void> _loadShortName() async {
    try {
      final rows = await db
          .from('clubs')
          .select('team_names')
          .eq('id', widget.club.clubId);
      final names = rows.isEmpty ? null : rows.first['team_names'] as List?;
      if (mounted && _shortName.text.isEmpty && (names?.isNotEmpty ?? false)) {
        setState(() => _shortName.text = names!.first as String);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _teamName.dispose();
    _shortName.dispose();
    _boysOverall.dispose();
    _girlsOverall.dispose();
    super.dispose();
  }

  Future<List<ReportMeet>> _loadMeets() async {
    final rows = await db
        .from('result_imports')
        .select('meet_name, swim_date, end_date')
        .eq('club_id', widget.club.clubId)
        .order('swim_date', ascending: false)
        .limit(300);
    final seen = <String>{};
    return [
      for (final r in rows)
        if (seen.add(ReportMeet.fromUpload(r).key)) ReportMeet.fromUpload(r),
    ];
  }

  void _pick(ReportMeet meet) {
    setState(() {
      _meet = meet;
      _swims = _loadSwims(meet);
    });
  }

  Future<List<ReportSwim>> _loadSwims(ReportMeet meet) async {
    final rows = await db
        .from('swim_results')
        .select('*')
        .eq('club_id', widget.club.clubId)
        .eq('meet_name', meet.meetName)
        .gte('swim_date', dbDate(meet.start))
        .lte('swim_date', dbDate(meet.end ?? meet.start));
    final ids = {for (final r in rows) r['swimmer_id'] as String};
    if (ids.isEmpty) return const [];
    final swimmers = await db
        .from('swimmers')
        .select(swimmerColumns)
        .inFilter('id', ids.toList());
    final byId = {
      for (final s in swimmers) s['id'] as String: Swimmer.fromRow(s),
    };
    return [
      for (final r in rows)
        if (byId[r['swimmer_id']] != null)
          ReportSwim.fromRow(r, byId[r['swimmer_id']]!),
    ];
  }

  MeetReport _report(List<ReportSwim> swims) => MeetReport(
    teamName: _teamName.text.trim().isEmpty
        ? widget.club.clubName
        : _teamName.text.trim(),
    meetName: tidyMeetName(_meet!.meetName),
    start: _meet!.start,
    end: _meet!.end,
    swims: swims,
    boysOverall: _boysOverall.text,
    shortName: _shortName.text,
    girlsOverall: _girlsOverall.text,
  );

  void _save(List<ReportSwim> swims, String how) {
    final report = _report(swims);
    try {
      if (how == 'word') {
        saveBytesFile(
          reportFileName(report.meetName, 'docx'),
          reportToDocx(report.toDoc()),
          docxMimeType,
        );
      } else {
        printHtml(reportToHtml(report.toDoc()));
      }
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Downloading works in the web app.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Meet report')),
      body: FutureBuilder<List<ReportMeet>>(
        future: _meets,
        builder: (context, snapshot) {
          final meets = snapshot.data;
          if (meets == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _meets = _loadMeets()),
            );
          }
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Make a Team Performance Report for one meet: medal '
                    'tally, most improved swimmers and every swim. Download '
                    'it as Word to add your logo or change the header and '
                    'footer, or save it as a PDF to share.',
                  ),
                  const SizedBox(height: 16),
                  if (meets.isEmpty)
                    const Text(
                      'No meets yet. Upload Hy-Tek results first, then come '
                      'back here.',
                    )
                  else
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _meet == null
                          ? null
                          : (meets.any((m) => m.key == _meet!.key)
                                ? _meet!.key
                                : null),
                      decoration: const InputDecoration(
                        labelText: 'Meet',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final m in meets)
                          DropdownMenuItem(
                            value: m.key,
                            child: Text(
                              m.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (k) {
                        final m = meets.where((x) => x.key == k).firstOrNull;
                        if (m != null) _pick(m);
                      },
                    ),
                  if (_swims != null) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _teamName,
                            decoration: const InputDecoration(
                              labelText: 'Team name on the report',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _shortName,
                            decoration: const InputDecoration(
                              labelText: 'Short name',
                              hintText: 'e.g. XSSC',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _boysOverall,
                            decoration: const InputDecoration(
                              labelText: 'Boys overall ranking (optional)',
                              hintText: 'e.g. 2nd place',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _girlsOverall,
                            decoration: const InputDecoration(
                              labelText: 'Girls overall ranking (optional)',
                              hintText: 'e.g. 1st place',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    FutureBuilder<List<ReportSwim>>(
                      future: _swims,
                      builder: (context, snap) {
                        final swims = snap.data;
                        if (swims == null) {
                          return LoadState(
                            error: snap.error,
                            onRetry: () => _pick(_meet!),
                          );
                        }
                        return _Preview(
                          report: _report(swims),
                          onSave: (how) => _save(swims, how),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A short look at the report before it is downloaded.
class _Preview extends StatelessWidget {
  const _Preview({required this.report, required this.onSave});
  final MeetReport report;
  final void Function(String how) onSave;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (report.swims.isEmpty) {
      return const Text('No times saved for this meet.');
    }
    final swimmers = {for (final s in report.swims) s.swimmerId}.length;
    final medals = report.swims
        .where((s) => s.place != null && s.place! <= 3)
        .length;
    final seeds = report.swims.where((s) => s.seedCs != null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => onSave('word'),
              icon: const Icon(Icons.description_outlined),
              label: const Text('Download Word (.docx)'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => onSave('pdf'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Save as PDF'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'For PDF, pick "Save as PDF" as the printer in the window that '
          'opens.',
          style: text.bodySmall,
        ),
        const SizedBox(height: 16),
        Text(
          '$swimmers swimmers  ·  ${report.swims.length} swims  ·  '
          '$medals medals  ·  ${report.courseLabel}',
          style: text.titleSmall,
        ),
        if (!report.hasPlaces)
          const _Note(
            'No places are saved for this meet, so the medal tally is left '
            'out. If the results PDF has places, upload it again to add '
            'them (the times won\'t be saved twice).',
          ),
        if (seeds == 0)
          const _Note(
            'No seed times are saved for this meet, so Most improved is '
            'left out. Results that print seed times add them when uploaded.',
          ),
        for (final g in MeetReport.genders) ...[
          const SizedBox(height: 16),
          Text(
            '${MeetReport.genderTitle(g)}: top medals',
            style: text.titleMedium,
          ),
          ..._topMedals(g),
          const SizedBox(height: 8),
          Text(
            '${MeetReport.genderTitle(g)}: most improved',
            style: text.titleMedium,
          ),
          ..._topImproved(g),
        ],
      ],
    );
  }

  List<Widget> _topMedals(String g) {
    final lines = report.medals(g).take(3).toList();
    if (lines.isEmpty) return const [Text('None')];
    return [
      for (final l in lines)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(radius: 14, child: Text('${l.place}')),
          title: Text(l.listName),
          trailing: Text(
            '${l.gold} gold  ·  ${l.silver} silver  ·  ${l.bronze} bronze',
          ),
        ),
    ];
  }

  List<Widget> _topImproved(String g) {
    final lines = report.mostImproved(g).take(3).toList();
    if (lines.isEmpty) return const [Text('None')];
    return [
      for (final l in lines)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(radius: 14, child: Text('${l.place}')),
          title: Text(l.listName),
          trailing: Text('${pointsText(l.points)} pts'),
        ),
    ];
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 18),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
