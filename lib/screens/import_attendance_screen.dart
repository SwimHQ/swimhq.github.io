import 'package:material_ui/material_ui.dart';

import '../attendance_rules.dart';
import '../settings/settings_button.dart';
import '../attendance_sheet.dart';
import '../hytek.dart' show NamedSwimmer, likelySwimmers, nameKeyOf;
import '../import/pdf_picker.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';
import 'import_results_screen.dart' show PickSwimmerDialog;
import 'swimmer_form.dart';

/// Lets the coach pick a monthly attendance sheet PDF, then opens the
/// check screen. Returns true when marks were saved.
Future<bool> uploadAttendancePdf(BuildContext context, Membership club) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  if (!canReadPdfs) {
    say('Uploading attendance works in the web app for now.');
    return false;
  }
  PickedPdfWords? picked;
  try {
    picked = await pickPdfWords();
  } catch (e) {
    say(
      'Could not read that PDF. Check that it opens on this device and '
      'that you are online, then try again.',
    );
    return false;
  }
  if (picked == null || !context.mounted) return false;
  final sheet = parseAttendanceSheet(
    pagesFromJson(picked.pagesJson),
    fileName: picked.fileName,
  );
  if (sheet.rows.isEmpty || sheet.trainingDays.isEmpty) {
    say(
      'No attendance found in ${picked.fileName}. The PDF needs one row per '
      'swimmer and a column for each day of the month (1, 2, 3 ... 31).',
    );
    return false;
  }
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => ImportAttendanceScreen(
        club: club,
        sheet: sheet,
        fileName: picked!.fileName,
      ),
    ),
  );
  return saved == true;
}

/// One printed row and the swimmer it belongs to.
class _Line {
  _Line(this.row, this.swimmerId);
  final SheetRow row;
  String? swimmerId;

  /// True when the coach picked the swimmer by hand (remembered).
  bool linked = false;
}

/// Shows what was read from the sheet so the coach can check names and
/// the month before saving.
class ImportAttendanceScreen extends StatefulWidget {
  const ImportAttendanceScreen({
    super.key,
    required this.club,
    required this.sheet,
    required this.fileName,
  });
  final Membership club;
  final AttendanceSheet sheet;
  final String fileName;

  @override
  State<ImportAttendanceScreen> createState() => _ImportAttendanceScreenState();
}

class _ImportAttendanceScreenState extends State<ImportAttendanceScreen> {
  late Future<List<Swimmer>> _swimmers = _load();
  List<_Line>? _lines;
  List<Group> _groups = const [];
  late int _year = widget.sheet.year ?? DateTime.now().year;
  late int? _month = widget.sheet.month;
  bool _replace = false;
  bool _saving = false;

  Future<List<Swimmer>> _load() async {
    final clubId = widget.club.clubId;
    final results = await Future.wait([
      selectAllRows(
        () => db
            .from('swimmers')
            .select(swimmerColumns)
            .eq('club_id', clubId)
            .neq('status', 'left')
            .order('id'),
      ),
      db
          .from('swimmer_name_aliases')
          .select('name_key, swimmer_id')
          .eq('club_id', clubId),
      db.from('groups').select().eq('club_id', clubId),
    ]);
    _groups = sortGroups([
      for (final r in results[2])
        if (r['archived_at'] == null) Group.fromRow(r),
    ]);
    final swimmers = [for (final r in results[0]) Swimmer.fromRow(r)]
      ..sort(compareSwimmers);
    final aliases = {
      for (final r in results[1])
        r['name_key'] as String: r['swimmer_id'] as String,
    };
    final named = [
      for (final s in swimmers)
        NamedSwimmer(s.id, s.firstName, s.lastName, s.birthDate),
    ];
    _lines ??= [
      for (final row in widget.sheet.rows)
        _Line(row, matchSheetRow(row, named, aliases)),
    ];
    return swimmers;
  }

  int get _daysInMonth =>
      _month == null ? 31 : DateTime(_year, _month! + 1, 0).day;

  Future<void> _pick(List<Swimmer> swimmers, _Line line) async {
    final parts = line.row.nameParts;
    final named = [
      for (final s in swimmers) NamedSwimmer(s.id, s.firstName, s.lastName),
    ];
    final likely = likelySwimmers(parts.first, parts.last, named);
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => PickSwimmerDialog(
        printedName: line.row.printedName,
        swimmers: swimmers,
        likelyIds: [for (final s in likely) s.id],
        allowNone: true,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      line.swimmerId = picked.isEmpty ? null : picked;
      line.linked = picked.isNotEmpty;
    });
  }

  /// Adds a swimmer who isn't in the app yet, with the name from the
  /// sheet filled in (the coach adds birthday, gender and group).
  Future<void> _add(List<Swimmer> swimmers, _Line line) async {
    final parts = line.row.nameParts;
    final form = await showSwimmerForm(
      context,
      groups: _groups,
      firstName: tidyNamePart(parts.first),
      lastName: tidyNamePart(parts.last),
      note: 'From the attendance sheet: ${line.row.printedName}.',
    );
    if (form == null || !mounted) return;
    // Same name and birthday = the swimmer already in the club.
    for (final x in swimmers) {
      if (nameKeyOf(x.firstName, x.lastName) ==
              nameKeyOf(form.firstName, form.lastName) &&
          dbDate(x.birthDate) == dbDate(form.birthDate)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '${x.fullName} is already in the club, so this row goes to '
                'them.',
              ),
            ),
          );
        setState(() {
          line.swimmerId = x.id;
          line.linked = true;
        });
        return;
      }
    }
    String? id;
    final ok = await runAction(context, () async {
      final row = await db
          .from('swimmers')
          .insert({
            'club_id': widget.club.clubId,
            'first_name': form.firstName,
            'last_name': form.lastName,
            'birth_date': dbDate(form.birthDate),
            'gender': form.gender,
            if (form.nickname != null) 'nickname': form.nickname,
            'current_group_id': form.groupId,
          })
          .select(swimmerColumns)
          .single();
      final added = Swimmer.fromRow(row);
      swimmers
        ..add(added)
        ..sort(compareSwimmers);
      id = added.id;
    }, done: '${form.firstName} ${form.lastName} added to the club.');
    if (ok && mounted) {
      setState(() {
        line.swimmerId = id;
        // Remember the printed name when it differs from the app's.
        line.linked =
            nameKeyOf(parts.first, parts.last) !=
            nameKeyOf(form.firstName, form.lastName);
      });
    }
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final lines = _lines ?? const <_Line>[];
    final chosen = lines.where((l) => l.swimmerId != null).toList();
    String? problem;
    if (_month == null) {
      problem = 'Pick the month of this sheet.';
    } else if (chosen.isEmpty) {
      problem = 'No swimmers are matched, so there is nothing to save.';
    } else if ({for (final l in chosen) l.swimmerId}.length < chosen.length) {
      problem =
          'Two rows are matched to the same swimmer. Change one of them '
          'first.';
    }
    if (problem != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    final marks = [
      for (final l in chosen)
        for (final e in widget.sheet.statusesFor(l.row, _daysInMonth).entries)
          {
            'swimmer_id': l.swimmerId,
            'day': dbDate(DateTime(_year, _month!, e.key)),
            'status': e.value,
          },
    ];
    final aliases = [
      for (final l in chosen)
        if (l.linked)
          {
            'name_key': nameKeyOf(l.row.nameParts.first, l.row.nameParts.last),
            'swimmer_id': l.swimmerId,
          },
    ];
    setState(() => _saving = true);
    Map<String, dynamic>? result;
    await runAction(context, () async {
      final r = await db.rpc(
        'import_attendance_sheet',
        params: {
          'p_club_id': widget.club.clubId,
          'p_marks': marks,
          'p_replace': _replace,
          'p_aliases': aliases,
        },
      );
      result = Map<String, dynamic>.from(r as Map);
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (result == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Attendance uploaded'),
        content: Text(uploadSummary(result!)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Check attendance sheet'),
        actions: const [TopBarEnd()],
      ),
      body: FutureBuilder<List<Swimmer>>(
        future: _swimmers,
        builder: (context, snapshot) {
          final swimmers = snapshot.data;
          final lines = _lines;
          if (swimmers == null || lines == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _swimmers = _load()),
            );
          }
          return _body(context, swimmers, lines);
        },
      ),
    );
  }

  Widget _body(
    BuildContext context,
    List<Swimmer> swimmers,
    List<_Line> lines,
  ) {
    final text = Theme.of(context).textTheme;
    final byId = {for (final s in swimmers) s.id: s};
    final days =
        widget.sheet.trainingDays.where((d) => d <= _daysInMonth).toList()
          ..sort();
    final unknown = widget.sheet.unknownMarks.toList()..sort();
    final matched = lines.where((l) => l.swimmerId != null).length;
    final thisYear = DateTime.now().year;
    final years = {
      for (var y = thisYear - 3; y <= thisYear; y++) y,
      _year,
    }.toList()..sort();
    final markCount = [
      for (final l in lines)
        if (l.swimmerId != null)
          widget.sheet.statusesFor(l.row, _daysInMonth).length,
    ].fold(0, (a, b) => a + b);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(widget.fileName, style: text.titleMedium),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _month,
                    decoration: const InputDecoration(labelText: 'Month'),
                    items: [
                      for (var m = 1; m <= 12; m++)
                        DropdownMenuItem(value: m, child: Text(monthName(m))),
                    ],
                    onChanged: (m) => setState(() => _month = m),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 120,
                  child: DropdownButtonFormField<int>(
                    initialValue: _year,
                    decoration: const InputDecoration(labelText: 'Year'),
                    items: [
                      for (final y in years)
                        DropdownMenuItem(value: y, child: Text('$y')),
                    ],
                    onChanged: (y) => setState(() => _year = y ?? _year),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Training days found (${days.length}): ${days.join(', ')}'),
            const SizedBox(height: 4),
            Text(
              'P = Present, L/E = Late, E = Early-Up, C = Competition. '
              'A blank box on a training day = Absent.',
              style: text.bodySmall,
            ),
            if (unknown.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Marks not read (left out): ${unknown.join(', ')}',
                style: text.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            if (!widget.club.isHeadCoach) ...[
              const SizedBox(height: 8),
              Text(
                'For days more than ${AttendanceRules.shown.editDays} days '
                'ago, only days with no mark yet '
                'are filled. Changing an older mark is for the head coach.',
                style: text.bodySmall,
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _replace,
              onChanged: (v) => setState(() => _replace = v),
              title: const Text('Replace marks already in the app'),
              subtitle: Text(
                _replace
                    ? 'The sheet wins where a day was already marked.'
                    : 'Days already marked in the app are kept as they are.',
              ),
            ),
            const Divider(),
            Text(
              'Swimmers ($matched of ${lines.length} matched)',
              style: text.titleMedium,
            ),
            Text(
              'Tap a name to change who it is, or to skip it.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 4),
            for (final l in lines) _lineTile(context, swimmers, byId, l),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving || matched == 0 ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: Text('Save $markCount marks'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lineTile(
    BuildContext context,
    List<Swimmer> swimmers,
    Map<String, Swimmer> byId,
    _Line l,
  ) {
    final swimmer = l.swimmerId == null ? null : byId[l.swimmerId];
    final counts = countStatuses(
      widget.sheet.statusesFor(l.row, _daysInMonth).values,
    );
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
        swimmer == null ? Icons.help_outline : Icons.check_circle,
        color: swimmer == null ? scheme.error : scheme.primary,
      ),
      title: Text(l.row.printedName),
      subtitle: Text(
        swimmer == null
            ? 'Not matched: skipped. Pick the swimmer, or add them if new.'
            : '${swimmer.listName} · $counts',
      ),
      trailing: swimmer == null
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  onPressed: () => _add(swimmers, l),
                  icon: const Icon(Icons.person_add),
                  label: const Text('Add swimmer'),
                ),
                IconButton(
                  tooltip: 'Pick the swimmer',
                  onPressed: () => _pick(swimmers, l),
                  icon: const Icon(Icons.edit),
                ),
              ],
            )
          : const Icon(Icons.edit),
      onTap: () => _pick(swimmers, l),
    );
  }
}

/// "15 Present · 2 Late · 3 Absent".
String countStatuses(Iterable<String> statuses) {
  const labels = {
    'present': 'Present',
    'competition': 'Competition',
    'late': 'Late',
    'early_up': 'Early-Up',
    'dnf': 'DNF',
    'absent': 'Absent',
  };
  final counts = <String, int>{};
  for (final s in statuses) {
    counts[s] = (counts[s] ?? 0) + 1;
  }
  final parts = [
    for (final e in labels.entries)
      if ((counts[e.key] ?? 0) > 0) '${counts[e.key]} ${e.value}',
  ];
  return parts.isEmpty ? 'No marks' : parts.join(' · ');
}

/// What the database did, in plain words.
String uploadSummary(Map<String, dynamic> r) {
  int n(String key) => (r[key] as num?)?.toInt() ?? 0;
  final lines = <String>[
    '${n('saved')} marks saved.',
    if (n('kept') > 0)
      '${n('kept')} days were already marked in the app and were kept.',
    if (n('sessions_added') > 0)
      '${n('sessions_added')} training sessions were added for days the app '
          'had no session ("From attendance sheet").',
    if (n('too_old') > 0)
      '${n('too_old')} marks not changed: already marked more than '
          '${AttendanceRules.shown.editDays} days '
          'ago (only the head coach can change those).',
    if (n('no_group') > 0)
      '${n('no_group')} marks skipped: the swimmer had no group that day.',
    if (n('not_yet') > 0)
      '${n('not_yet')} marks skipped: today or later (take those on the day).',
  ];
  return lines.join('\n');
}
