import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand/brand_colors.dart';
import '../hytek.dart' show NamedSwimmer;
import '../import/pdf_picker.dart';
import '../meet_program.dart';
import 'common.dart';

/// The storage bucket for meet files (see migration meet_files.sql).
const meetFilesBucket = 'meet-files';

/// One file on a meet.
class MeetFile {
  MeetFile.fromRow(Map<String, dynamic> r)
    : id = r['id'] as String,
      kind = r['kind'] as String? ?? 'other',
      fileName = r['file_name'] as String? ?? '',
      path = r['path'] as String? ?? '',
      session = r['session'] as String?;
  final String id;
  final String kind;
  final String fileName;
  final String path;
  final String? session;

  String get kindLabel => switch (kind) {
    'program' => 'Meet program',
    'timeline' => 'Timeline',
    _ => 'File',
  };
}

/// A storage-safe file name: letters, digits, dots, dashes.
String safeFileName(String name) {
  final cleaned = name
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-')
      .replaceAll(RegExp(r'-+'), '-');
  final trimmed = cleaned.length > 80
      ? cleaned.substring(cleaned.length - 80)
      : cleaned;
  return trimmed.isEmpty ? 'file' : trimmed;
}

/// Deletes an event and the PDFs uploaded to it. The database only forgets
/// the files with the event; the PDFs hold names, so they are removed from
/// storage too.
Future<void> deleteEventAndFiles(String eventId) async {
  final paths = [
    for (final row
        in await db.from('event_files').select('path').eq('event_id', eventId))
      row['path'] as String,
  ];
  await db.rpc('delete_event', params: {'p_event_id': eventId});
  if (paths.isEmpty) return;
  try {
    await db.storage.from(meetFilesBucket).remove(paths);
  } catch (_) {
    // The event is gone; nobody can open the files from the app any more.
  }
}

/// Opens a meet file (a short-lived private link) in the browser.
Future<void> openMeetFile(BuildContext context, MeetFile f) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final url = await db.storage
        .from(meetFilesBucket)
        .createSignedUrl(f.path, 60 * 60);
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok) throw Exception('not opened');
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not open the file. Try again.')),
    );
  }
}

/// The meet's programs and timelines. Everyone in the club can open them.
/// With [clubId] (coaches), there are buttons to upload and delete.
class MeetFilesSection extends StatefulWidget {
  const MeetFilesSection({
    super.key,
    required this.eventId,
    this.clubId,
    this.meetDate,
  });
  final String eventId;

  /// Set for coaches: shows the upload and delete buttons.
  final String? clubId;

  /// The meet's first day, for checking swimmers' ages.
  final DateTime? meetDate;

  @override
  State<MeetFilesSection> createState() => _MeetFilesSectionState();
}

class _MeetFilesSectionState extends State<MeetFilesSection> {
  late Future<List<MeetFile>?> _files = _load();
  bool _busy = false;

  bool get _canEdit => widget.clubId != null;

  /// Null when the database update hasn't been run yet.
  Future<List<MeetFile>?> _load() async {
    try {
      final rows = await db
          .from('event_files')
          .select('id, kind, file_name, path, session')
          .eq('event_id', widget.eventId)
          .order('uploaded_at');
      return [for (final r in rows) MeetFile.fromRow(r)];
    } catch (_) {
      return null;
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// The swimmers to look for in a meet program: those ticked as going,
  /// or (when nobody is ticked) the whole roster, but then only lanes of
  /// the club's team names.
  Future<(List<NamedSwimmer>, List<String>?)> _swimmersToFind() async {
    final clubId = widget.clubId!;
    final going = await selectAllRows(
      () => db
          .from('event_swimmers')
          .select('swimmer_id')
          .eq('event_id', widget.eventId)
          .order('swimmer_id'),
    );
    final ids = {for (final r in going) r['swimmer_id'] as String};
    final rows = await selectAllRows(
      () => db
          .from('swimmers')
          .select('id, first_name, last_name, birth_date')
          .eq('club_id', clubId)
          .eq('status', 'active')
          .order('id'),
    );
    final roster = [
      for (final r in rows)
        if (ids.isEmpty || ids.contains(r['id']))
          NamedSwimmer(
            r['id'] as String,
            r['first_name'] as String? ?? '',
            r['last_name'] as String? ?? '',
            DateTime.tryParse(r['birth_date'] as String? ?? ''),
          ),
    ];
    if (ids.isNotEmpty) return (roster, null);
    final club = await db
        .from('clubs')
        .select('team_names')
        .eq('id', clubId)
        .maybeSingle();
    final teams = [
      for (final t in (club?['team_names'] as List?) ?? const []) t as String,
    ];
    return (roster, teams);
  }

  Future<void> _upload(String kind) async {
    if (!canReadPdfs) {
      _say('Uploading files works in the web app for now.');
      return;
    }
    PickedMeetFile? picked;
    try {
      picked = await pickMeetFile();
    } catch (_) {
      _say(
        'Could not read that file. Check that it opens on this device and '
        'that you are online, then try again.',
      );
      return;
    }
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    final clubId = widget.clubId!;
    final path =
        '$clubId/${widget.eventId}/'
        '${DateTime.now().millisecondsSinceEpoch}-${safeFileName(picked.fileName)}';
    var uploaded = false;
    try {
      // A meet program: find the swimmers' events, heats and lanes.
      MeetProgram? program;
      var swims = <GoingSwim>[];
      if (kind == 'program' && picked.isPdf) {
        program = parseMeetProgram(picked.pagesJson, fileName: picked.fileName);
        if (program.entries.isNotEmpty) {
          final (swimmers, teams) = await _swimmersToFind();
          swims = matchGoingSwimmers(
            program,
            swimmers,
            teamNames: teams,
            meetDate: widget.meetDate,
          );
        }
      }
      await db.storage
          .from(meetFilesBucket)
          .uploadBinary(
            path,
            picked.bytes,
            fileOptions: FileOptions(contentType: picked.mimeType),
          );
      uploaded = true;
      await db.rpc(
        'add_event_file',
        params: {
          'p_event_id': widget.eventId,
          'p_kind': kind,
          'p_file_name': picked.fileName,
          'p_path': path,
          'p_session': program?.session,
          'p_swims': [
            for (final (i, s) in swims.indexed)
              {
                'swimmer_id': s.swimmerId,
                'sort': i,
                'event_number': s.entry.eventNumber,
                'age_group': s.entry.ageGroup,
                'race': s.entry.race,
                'heat': s.entry.heat,
                'lane': s.entry.lane,
                'seed': s.entry.seed,
                'relay_team': s.entry.isRelay ? s.entry.displayName : null,
              },
          ],
        },
      );
      if (kind == 'program') {
        if (program == null || program.entries.isEmpty) {
          _say(
            'Saved. No heats were found in it, so swimmers won\'t see '
            'their lanes from this file.',
          );
        } else {
          final people = {for (final s in swims) s.swimmerId}.length;
          _say(
            'Saved. Found ${swims.length} swim${swims.length == 1 ? '' : 's'} '
            'for $people swimmer${people == 1 ? '' : 's'}. They now see their '
            'event, heat and lane.',
          );
        }
      } else {
        _say('Saved. Swimmers and parents can open it.');
      }
    } catch (e) {
      if (uploaded) {
        try {
          await db.storage.from(meetFilesBucket).remove([path]);
        } catch (_) {}
      }
      _say(
        e is StorageException || e is PostgrestException
            ? 'Could not save the file: ${(e as dynamic).message}'
            : 'Could not save the file. Please try again.',
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _files = _load();
    });
  }

  Future<void> _delete(MeetFile f) async {
    final yes = await confirm(
      context,
      title: 'Delete ${f.fileName}?',
      message: f.kind == 'program'
          ? 'Swimmers will no longer see their heats and lanes from it.'
          : 'Swimmers and parents will no longer see it.',
      yes: 'Delete',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(context, () async {
      final path = await db.rpc(
        'delete_event_file',
        params: {'p_file_id': f.id},
      );
      if (path is String) {
        try {
          await db.storage.from(meetFilesBucket).remove([path]);
        } catch (_) {}
      }
    }, done: 'File deleted.');
    if (ok && mounted) setState(() => _files = _load());
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FutureBuilder<List<MeetFile>?>(
      future: _files,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final files = snap.data;
        // Database update not run yet: hide the section.
        if (files == null) return const SizedBox.shrink();
        if (files.isEmpty && !_canEdit) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Meet program and timelines', style: text.titleSmall),
            if (files.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  'Upload the meet program (heat sheet PDF) and SwimHQ shows '
                  'each swimmer going their event, heat and lane. Timelines '
                  'and other files can be opened by swimmers and parents.',
                  style: text.bodySmall,
                ),
              ),
            for (final f in files)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  f.kind == 'program'
                      ? Icons.format_list_numbered
                      : f.kind == 'timeline'
                      ? Icons.schedule
                      : Icons.description_outlined,
                ),
                title: Text(f.fileName),
                subtitle: Text(
                  [f.kindLabel, if (f.session != null) f.session!].join(' · '),
                ),
                onTap: () => openMeetFile(context, f),
                trailing: _canEdit
                    ? IconButton(
                        tooltip: 'Delete',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _busy ? null : () => _delete(f),
                      )
                    : const Icon(Icons.open_in_new, size: 18),
              ),
            if (_canEdit)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: _busy ? null : () => _upload('program'),
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Upload meet program'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _upload('timeline'),
                      icon: const Icon(Icons.schedule),
                      label: const Text('Upload timeline'),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A swimmer's swims at the soonest meet that hasn't ended and has a
/// program, in program order. Empty when there are none, or before the
/// database update for meet files.
Future<List<Map<String, dynamic>>> loadMeetSwims(String swimmerId) async {
  try {
    final rows = List<Map<String, dynamic>>.from(
      await db.rpc('swimmer_meet_swims', params: {'p_swimmer_id': swimmerId})
          as List,
    );
    return [
      for (final r in rows)
        if (r['event_id'] == rows.first['event_id']) r,
    ];
  } catch (_) {
    return const [];
  }
}

/// A swimmer's swims at one meet: session, event, heat and lane, one line
/// each (two when the words don't fit).
class MeetSwimsTable extends StatelessWidget {
  const MeetSwimsTable({super.key, required this.rows, this.heading});
  final List<Map<String, dynamic>> rows;
  final String? heading;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final strong = text.bodyMedium!.copyWith(fontWeight: FontWeight.w600);
    TextSpan number(String word, Object value) => TextSpan(
      children: [
        TextSpan(text: '$word '),
        TextSpan(text: '$value', style: strong),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? c.surfaceMuted
            : c.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heading != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(heading!, style: text.titleSmall),
            ),
          for (final (i, r) in rows.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: i == 0 && heading == null
                  ? null
                  : BoxDecoration(
                      border: Border(top: BorderSide(color: c.border)),
                    ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        if (_said(r['session']) case final session?)
                          TextSpan(
                            text: '${titleCaseWords(session)}   ',
                            style: TextStyle(color: c.secondaryText),
                          ),
                        TextSpan(
                          text:
                              '#${r['event_number']} ${_said(r['race']) ?? ''}'
                                  .trim(),
                          style: strong,
                        ),
                      ],
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      children: [
                        if (r['heat'] != null) number('Heat', r['heat']),
                        if (r['lane'] != null) ...[
                          if (r['heat'] != null) const TextSpan(text: '   '),
                          number('Lane', r['lane']),
                        ],
                        if (_said(r['relay_team']) case final team?)
                          TextSpan(text: '   $team'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String? _said(Object? value) {
    final s = (value as String?)?.trim() ?? '';
    return s.isEmpty ? null : s;
  }
}

/// "DAY 3 AM" -> "Day 3 AM" (AM/PM kept).
String titleCaseWords(String s) => s.replaceAllMapped(
  RegExp(r'[A-Za-z]+'),
  (m) => RegExp(r'^(AM|PM)$').hasMatch(m[0]!)
      ? m[0]!
      : m[0]![0].toUpperCase() + m[0]!.substring(1).toLowerCase(),
);
