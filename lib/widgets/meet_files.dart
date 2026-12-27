import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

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

/// A swimmer's swims at meets that haven't ended, for the card next to
/// their name: one entry per meet, swims in program order.
class MeetSwimsCard extends StatefulWidget {
  const MeetSwimsCard({super.key, required this.swimmerId});
  final String swimmerId;

  @override
  State<MeetSwimsCard> createState() => _MeetSwimsCardState();
}

class _MeetSwimsCardState extends State<MeetSwimsCard> {
  late Future<List<Map<String, dynamic>>> _rows = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    try {
      final rows = await db.rpc(
        'swimmer_meet_swims',
        params: {'p_swimmer_id': widget.swimmerId},
      );
      return List<Map<String, dynamic>>.from(rows as List);
    } catch (_) {
      // Database update not run yet, or no access: no card.
      return const [];
    }
  }

  @override
  void didUpdateWidget(MeetSwimsCard old) {
    super.didUpdateWidget(old);
    if (old.swimmerId != widget.swimmerId) _rows = _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _rows,
      builder: (context, snap) {
        final rows = snap.data ?? const [];
        if (rows.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        // Only the soonest meet, so the card stays small.
        final meetId = rows.first['event_id'];
        final title = rows.first['title'] as String? ?? 'Meet';
        final swims = [
          for (final r in rows)
            if (r['event_id'] == meetId) r,
        ];
        return Card(
          margin: EdgeInsets.zero,
          color: scheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.emoji_events,
                      size: 18,
                      color: scheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final r in swims)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      meetSwimLine(r),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "Day 3 AM · #301 50 Free · Heat 6 · Lane 5" (relays add the team).
String meetSwimLine(Map<String, dynamic> r) {
  final session = (r['session'] as String?)?.trim();
  final race = (r['race'] as String?)?.trim() ?? '';
  final relay = (r['relay_team'] as String?)?.trim();
  return [
    if (session != null && session.isNotEmpty) titleCaseWords(session),
    '#${r['event_number']} $race'.trim(),
    if (r['heat'] != null) 'Heat ${r['heat']}',
    if (r['lane'] != null) 'Lane ${r['lane']}',
    if (relay != null && relay.isNotEmpty) relay,
  ].join(' · ');
}

/// "DAY 3 AM" -> "Day 3 AM" (AM/PM kept).
String titleCaseWords(String s) => s.replaceAllMapped(
  RegExp(r'[A-Za-z]+'),
  (m) => RegExp(r'^(AM|PM)$').hasMatch(m[0]!)
      ? m[0]!
      : m[0]![0].toUpperCase() + m[0]!.substring(1).toLowerCase(),
);
