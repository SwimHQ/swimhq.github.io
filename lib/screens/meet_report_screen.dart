import '../settings/settings_button.dart';

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../club_logo/club_logo.dart';
import '../export/export.dart';
import '../export/report_doc.dart';
import '../improvement_rule.dart';
import '../logic.dart';
import '../last_meet.dart';
import '../meet_report.dart';
import '../models.dart';
import '../report_templates.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/own_template_button.dart';
import '../widgets/place_badge.dart';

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

  /// How the club counts improvement points, read with the swims.
  ImprovementRule _rule = ImprovementRule.standard;

  /// False while the sharing loads, or when it isn't set up (its SQL
  /// hasn't been run).
  bool _canShare = false;

  /// Until when parents can open the picked meet's report; null when it
  /// isn't shared now.
  DateTime? _sharedUntil;
  bool _sharing = false;

  /// The logos for the report header (null when there is none): school
  /// on the left, club on the right.
  Uint8List? _logo;
  Uint8List? _schoolLogo;

  late final _teamName = TextEditingController(text: widget.club.clubName);
  final _boysOverall = TextEditingController();
  final _girlsOverall = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.meet != null) _pick(widget.meet!);
    ClubLogos.forReports(widget.club.clubId).then((logos) {
      _logo = logos.club;
      _schoolLogo = logos.school;
    });
  }

  @override
  void dispose() {
    _teamName.dispose();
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
      _canShare = false;
      _sharedUntil = null;
    });
    _loadShared(meet);
  }

  Future<void> _loadShared(ReportMeet meet) async {
    if (!widget.club.isCoach) return;
    try {
      final rows = await db
          .from('shared_meet_reports')
          .select('shared_at')
          .eq('club_id', widget.club.clubId)
          .eq('meet_name', meet.meetName)
          .eq('first_day', dbDate(meet.start))
          .eq('last_day', dbDate(meet.end ?? meet.start));
      if (mounted && _meet == meet) {
        final until = rows.isEmpty
            ? null
            : DateTime.parse(rows.first['shared_at'] as String)
                  .toLocal()
                  .add(reportSharedFor);
        setState(() {
          _canShare = true;
          _sharedUntil = until != null && until.isAfter(DateTime.now())
              ? until
              : null;
        });
      }
    } catch (_) {
      // Without its SQL there is nothing to share yet.
    }
  }

  Future<void> _share() async {
    final meet = _meet!;
    setState(() => _sharing = true);
    final ok = await runAction(
      context,
      () => db.rpc(
        'share_meet_report',
        params: {
          'p_club_id': widget.club.clubId,
          'p_meet_name': meet.meetName,
          'p_first_day': dbDate(meet.start),
          'p_last_day': dbDate(meet.end ?? meet.start),
        },
      ),
      done: 'Shared with parents.',
    );
    if (!mounted) return;
    setState(() {
      _sharing = false;
      if (ok && _meet == meet) {
        _sharedUntil = DateTime.now().add(reportSharedFor);
      }
    });
  }

  Future<List<ReportSwim>> _loadSwims(ReportMeet meet) async {
    _rule = await loadImprovementRule(widget.club.clubId);
    final rows = await db
        .from('swim_results')
        .select('*')
        .eq('club_id', widget.club.clubId)
        .eq('meet_name', meet.meetName)
        .gte('swim_date', dbDate(meet.start))
        .lte('swim_date', dbDate(meet.end ?? meet.start));
    // Disqualified swims ("DQ" as the rank). Before the DQ update was run
    // in Supabase there is no such table: then the report has none.
    var dqRows = const <Map<String, dynamic>>[];
    try {
      dqRows = await db
          .from('dq_swims')
          .select('swimmer_id, course, stroke, distance, seed_cs, event_group')
          .eq('club_id', widget.club.clubId)
          .eq('meet_name', meet.meetName)
          .gte('swim_date', dbDate(meet.start))
          .lte('swim_date', dbDate(meet.end ?? meet.start));
    } catch (_) {}
    final ids = {
      for (final r in [...rows, ...dqRows]) r['swimmer_id'] as String,
    };
    if (ids.isEmpty) return const [];
    final swimmers = await db
        .from('swimmers')
        .select(swimmerColumns)
        .inFilter('id', ids.toList());
    final byId = {
      for (final s in swimmers) s['id'] as String: Swimmer.fromRow(s),
    };
    final swims = [
      for (final r in rows)
        if (byId[r['swimmer_id']] != null)
          ReportSwim.fromRow(r, byId[r['swimmer_id']]!),
      for (final r in dqRows)
        if (byId[r['swimmer_id']] != null)
          ReportSwim.fromDqRow(r, byId[r['swimmer_id']]!),
    ];
    // No seed time in the results: use the best time from before the meet.
    final missing = {
      for (final s in swims)
        if (s.seedCs == null && !s.dq) s.swimmerId,
    };
    if (missing.isEmpty) return swims;
    final earlier = await selectAllRows(
      () => db
          .from('swim_results')
          .select('swimmer_id, course, stroke, distance, time_cs')
          .inFilter('swimmer_id', missing.toList())
          .lt('swim_date', dbDate(meet.start))
          .order('id'),
    );
    return fillSeedsFromBests(swims, earlier);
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
    girlsOverall: _girlsOverall.text,
    logo: _logo,
    schoolLogo: _schoolLogo,
    rule: _rule,
  );

  Future<void> _save(List<ReportSwim> swims, String how) async {
    final report = _report(swims);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (how == 'word') {
        await saveBytesFile(
          reportFileName(report.meetName, 'docx'),
          reportToDocx(report.toDoc()),
          docxMimeType,
        );
      } else {
        await printHtml(reportToHtml(report.toDoc()));
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not save the report. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Meet report'),
      ),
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
                    'it as Word to change the header and footer, or save it '
                    'as a PDF to share. Your school logo goes in the top '
                    'left of each page and your club logo (Club Management tab) in the top right.',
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
                    TextField(
                      controller: _teamName,
                      decoration: const InputDecoration(
                        labelText: 'Team name on the report',
                        border: OutlineInputBorder(),
                      ),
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
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_canShare && swims.isNotEmpty) ...[
                              _ShareCard(
                                until: _sharedUntil,
                                onShare: _sharing ? null : _share,
                              ),
                              const SizedBox(height: 16),
                            ],
                            _Preview(
                              clubId: widget.club.clubId,
                              report: _report(swims),
                              onSave: (how) => _save(swims, how),
                            ),
                          ],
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

/// Lets parents open this report for 7 days. They see nothing of a meet
/// report until a coach shares it (Miguel, 2026-12-29).
class _ShareCard extends StatelessWidget {
  const _ShareCard({required this.until, required this.onShare});

  /// When parents stop seeing it; null when it isn't shared.
  final DateTime? until;

  /// Null while it is being saved.
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final end = until;
    return TitledCard(
      title: end == null ? 'Not shared with parents' : 'Shared with parents',
      icon: Icon(
        end == null ? Icons.visibility_off_outlined : Icons.visibility,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          Text(
            end == null
                ? 'Parents can\'t see this report now. Sharing shows them '
                      'the whole team\'s times, places and DQs at this meet '
                      'for 7 days. The rankings you type in above are not '
                      'included.'
                : 'Parents can see it until ${formatDayShort(end)}, then it '
                      'goes away by itself. If you share more than one '
                      'meet, they see the newest.',
          ),
          if (end == null) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onShare,
              icon: const Icon(Icons.family_restroom),
              label: const Text('Share with parents for 7 days'),
            ),
          ],
        ],
      ),
    );
  }
}

/// A short look at the report before it is downloaded.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.clubId,
    required this.report,
    required this.onSave,
  });
  final String clubId;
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
    final seeds = report.swims.where((s) => !s.dq && s.seedCs != null).length;
    final filled = report.swims.where((s) => s.seedFromBest).length;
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
            OwnTemplateButton(
              clubId: clubId,
              kind: TemplateKind.meet,
              fileName: reportFileName(report.meetName, 'docx'),
              fill: (template) =>
                  fillMeetTemplate(template, report, DateTime.now()),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'For PDF, pick "Save as PDF" as the printer in the window that '
          'opens. On a phone the report opens in a new tab: tap its '
          '"Save as PDF" button there.',
          style: text.bodySmall,
        ),
        const SizedBox(height: 16),
        Text(
          '$swimmers swimmers  ·  ${report.swims.length} swims  ·  '
          '$medals medals'
          '${report.dqCount > 0 ? '  ·  ${report.dqCount} DQ' : ''}'
          '  ·  ${report.courseLabel}',
          style: text.titleSmall,
        ),
        if (!report.hasPlaces)
          const _Note(
            'No places are saved for this meet, so the medal tally is left '
            'out. If the results PDF has places, upload it again to add '
            'them (the times won\'t be saved twice).',
          ),
        if (filled > 0)
          _Note(
            '$filled swims had no seed time in the results, so their best '
            'time before the meet is used.',
          ),
        if (seeds == 0)
          const _Note(
            'No seed times are saved for this meet and the swimmers have no '
            'earlier best times, so Most improved is left out.',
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
          leading: PlaceBadge(l.place),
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
          leading: PlaceBadge(l.place),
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
