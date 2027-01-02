import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../import/pdf_picker.dart';
import '../logic.dart';
import '../models.dart';
import '../time_standards.dart';
import '../widgets/common.dart';

/// A club's time standards (qualifying times). The head coach uploads
/// a standards PDF (for example the national Age Band Time Standard) or
/// deletes one. Everyone in the club sees the levels next to best times.
/// With [schoolId] (and no [club]) it is the school's list instead: the
/// school's admins upload standards that apply to every club in it.
class TimeStandardsScreen extends StatefulWidget {
  const TimeStandardsScreen({super.key, this.club, this.schoolId})
    : assert((club == null) != (schoolId == null));
  final Membership? club;
  final String? schoolId;

  @override
  State<TimeStandardsScreen> createState() => _TimeStandardsScreenState();
}

class _TimeStandardsScreenState extends State<TimeStandardsScreen> {
  late Future<List<Map<String, dynamic>>> _list = _load();

  bool get _forSchool => widget.schoolId != null;

  /// Head coach of the club, or (on the school page) a school admin.
  bool get _canManage => _forSchool || widget.club!.isHeadCoach;

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = _forSchool
        ? await db.rpc(
            'list_school_time_standards',
            params: {'p_school_id': widget.schoolId},
          )
        : await db.rpc(
            'list_time_standards',
            params: {'p_club_id': widget.club!.clubId},
          );
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _refresh() => setState(() => _list = _load());

  Future<void> _upload() async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    if (!canReadPdfs) {
      say('Uploading standards works in the web app for now.');
      return;
    }
    PickedPdf? picked;
    try {
      picked = await pickPdfText();
    } catch (_) {
      say(
        'Could not read that PDF. Check that it opens on this device and '
        'that you are online, then try again.',
      );
      return;
    }
    if (picked == null || !mounted) return;
    final parsed = parseTimeStandards(picked.text, fileName: picked.fileName);
    if (parsed.cuts.isEmpty) {
      say(
        'No standards found in ${picked.fileName}. The PDF needs tables '
        'like "BOYS-18  50FR  100FR ..." with one line per level '
        '(AAAA, AAA ...).',
      );
      return;
    }
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _CheckStandardScreen(
          clubId: widget.club?.clubId,
          schoolId: widget.schoolId,
          parsed: parsed,
          fileName: picked!.fileName,
          text: picked.text,
        ),
      ),
    );
    if (saved == true && mounted) _refresh();
  }

  Future<void> _delete(Map<String, dynamic> s) async {
    final sure = await confirm(
      context,
      title: 'Delete ${s['name']}?',
      message:
          'Its levels will no longer show next to best times. You can '
          'upload it again later.',
      yes: 'Delete',
    );
    if (!sure || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc('delete_time_standard', params: {'p_standard_id': s['id']}),
      done: 'Standard deleted.',
    );
    if (ok && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final head = _canManage;
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Time standards'),
      ),
      floatingActionButton: head
          ? FloatingActionButton.extended(
              onPressed: _upload,
              icon: const Icon(Icons.upload_file),
              label: const Text('Upload standards PDF'),
            )
          : null,
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _list,
        builder: (context, snap) {
          final list = snap.data;
          if (list == null) {
            return LoadState(error: snap.error, onRetry: _refresh);
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Each best time shows the level it reaches (for example '
                  'AA) and the time needed for the next level. The '
                  'swimmer\'s age is their age on Dec 31 of this year, '
                  'whenever the time was swum.${_forSchool ? ' Standards here apply to every '
                            'club in the school.' : ''}'
                  '${head ? '' : ' Only the head coach can upload '
                            'or delete standards.'}',
                ),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    head
                        ? 'No standards yet. Tap Upload standards PDF.'
                        : 'No standards yet.',
                  ),
                ),
              for (final s in list)
                ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: Text('${s['name']}'),
                  subtitle: Text(
                    '${!_forSchool && s['school_wide'] == true ? 'From the school  ·  ' : ''}'
                    '${courseShort(s['course'] as String)}  ·  '
                    '${(s['levels'] as List).join(', ')}  ·  '
                    '${s['cut_count']} times',
                  ),
                  // School-wide standards are deleted on the school page.
                  trailing: head && (_forSchool || s['school_wide'] != true)
                      ? IconButton(
                          tooltip: 'Delete',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _delete(s),
                        )
                      : null,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Shows what was read from the PDF; the coach names it, picks the
/// course and saves.
class _CheckStandardScreen extends StatefulWidget {
  const _CheckStandardScreen({
    required this.clubId,
    required this.schoolId,
    required this.parsed,
    required this.fileName,
    required this.text,
  });

  /// The PDF's text as read, for "Copy what was read".
  final String text;
  final String? clubId;
  final String? schoolId;
  final ParsedStandard parsed;
  final String fileName;

  @override
  State<_CheckStandardScreen> createState() => _CheckStandardScreenState();
}

class _CheckStandardScreenState extends State<_CheckStandardScreen> {
  late final _name = TextEditingController(text: _defaultName());
  late String? _course = widget.parsed.course;
  bool _saving = false;

  String _defaultName() {
    final t = widget.parsed.title.trim();
    if (t.isEmpty) return 'Time standard';
    // "AGE BAND NATIONAL TIME STANDARD 2026" -> "Age Band National Time Standard 2026"
    final words = t.split(RegExp(r'\s+'));
    final name = words
        .map(
          (w) => w.length <= 1
              ? w
              : w[0].toUpperCase() + w.substring(1).toLowerCase(),
        )
        .join(' ');
    return name.length > 80 ? name.substring(0, 80) : name;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final course = _course;
    if (name.isEmpty || course == null) return;
    final cuts = [
      for (final c in widget.parsed.cuts)
        if (isSwimEvent(c.stroke, c.distance, course)) c.toJson(),
    ];
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => db.rpc(
        'save_time_standard',
        params: {
          'p_club_id': widget.clubId,
          'p_school_id': widget.schoolId,
          'p_name': name,
          'p_course': course,
          'p_levels': widget.parsed.levels,
          'p_cuts': cuts,
          'p_file_name': widget.fileName,
        },
      ),
      done: 'Standard saved.',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.parsed;
    final theme = Theme.of(context);
    final short = p.shortTables;
    final missing = p.missingAges;
    final misprints = p.misprints;
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Check the standard'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Read ${p.cuts.length} times from ${widget.fileName}.',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Text('Pool', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          SegmentedButton<String>(
            emptySelectionAllowed: true,
            segments: const [
              ButtonSegment(value: 'scm', label: Text('Short course (SCM)')),
              ButtonSegment(value: 'lcm', label: Text('Long course (LCM)')),
            ],
            selected: _course == null ? <String>{} : {_course!},
            onSelectionChanged: (s) =>
                setState(() => _course = s.isEmpty ? null : s.first),
          ),
          if (_course == null)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Pick the pool these times are for.'),
            ),
          const SizedBox(height: 16),
          Text('Levels (fastest first): ${p.levels.join(', ')}'),
          const SizedBox(height: 8),
          Text('Tables found (${p.tables.length}):'),
          Text(p.tables.map((t) => t.label).join(', ')),
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'No table for: ${missing.join(', ')}. Swimmers of those ages '
              'won\'t get a level.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          if (short.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Some levels are missing in: '
              '${short.map((t) => '${t.label} (${t.levels.length} of ${p.levels.length})').join(', ')}. '
              'Those are saved as they are in the PDF.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          if (misprints.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'The PDF seems to have wrong times in: ${misprints.join(', ')}. '
              'A level is out of order there in at least one event, so '
              'the app skips that level for that event.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: widget.text));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Copied. Paste it to whoever is helping you check '
                      'the upload.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy what was read'),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saving || _course == null || _name.text.trim().isEmpty
                ? null
                : _save,
            icon: const Icon(Icons.check),
            label: const Text('Save standard'),
          ),
        ],
      ),
    );
  }
}
