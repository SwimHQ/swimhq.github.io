import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import 'common.dart';

/// The sessions a swimmer said they can't make, with what was said, by
/// session id. Null until the "Can't make it" SQL update has been run, so
/// the button stays hidden.
Future<Map<String, Absence>?> loadSwimmerAbsences(String swimmerId) =>
    _absences('session_id', 'swimmer_id', swimmerId);

/// Who said they can't make a session, with what was said, by swimmer id.
/// For the attendance list, which must open even if this can't be read.
Future<Map<String, Absence>> loadSessionAbsences(String sessionId) async =>
    await _absences('swimmer_id', 'session_id', sessionId) ?? const {};

Future<Map<String, Absence>?> _absences(
  String key,
  String filter,
  String id,
) async {
  try {
    // Newest first: only the coming sessions matter, and the server sends
    // at most 1000 rows.
    final rows = await db
        .from('absence_notices')
        .select('$key, reason, note')
        .eq(filter, id)
        .order('created_at', ascending: false);
    return {
      for (final r in rows)
        r[key] as String: (
          reason: r['reason'] as String,
          note: r['note'] as String?,
        ),
    };
  } catch (_) {
    return null;
  }
}

/// What was picked in "Can't make it".
typedef CantMakeIt = ({List<String> sessionIds, String reason, String? note});

/// Asks which of the coming sessions the swimmer will miss, and why. The
/// ones in [absences] are already reported and left out. Null = closed.
Future<CantMakeIt?> showCantMakeIt(
  BuildContext context, {
  required List<ScheduleEntry> entries,
  required Map<String, Absence> absences,
}) => showModalBottomSheet<CantMakeIt>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => CantMakeItSheet(
    sessions: [
      for (final e in entries)
        if (canReportAbsence(e) && !absences.containsKey(e.sessionId)) e,
    ],
  ),
);

/// The form behind the "Can't make it" button: pick a reason, add a
/// message if you like, tick the sessions, send.
class CantMakeItSheet extends StatefulWidget {
  const CantMakeItSheet({super.key, required this.sessions});
  final List<ScheduleEntry> sessions;

  @override
  State<CantMakeItSheet> createState() => _CantMakeItSheetState();
}

class _CantMakeItSheetState extends State<CantMakeItSheet> {
  final Set<String> _picked = {};
  String? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final reason = _reason;
    final ready = _picked.isNotEmpty && reason != null;
    return SafeArea(
      child: Padding(
        // Stays above the keyboard while typing.
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Can\'t make it', style: text.titleLarge),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      'Only the coaches and your family see this. The coach '
                      'decides if it counts as excused.',
                      style: muted,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('Reason', style: text.titleSmall),
                        for (final r in excuseReasons)
                          ChoiceChip(
                            label: Text(excuseLabel(r)),
                            showCheckmark: false,
                            selected: r == reason,
                            onSelected: (_) => setState(() => _reason = r),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: TextField(
                      controller: _note,
                      maxLength: 200,
                      minLines: 1,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Message to the coaches (optional)',
                        helperText: 'No need to share medical details.',
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      'Which training will be missed?',
                      style: text.titleSmall,
                    ),
                  ),
                  if (widget.sessions.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'The coaches already know about every session in the '
                        'next 2 weeks.',
                      ),
                    ),
                  for (final e in widget.sessions)
                    CheckboxListTile(
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _picked.contains(e.sessionId),
                      title: Text(
                        [
                          formatDayShort(e.date),
                          timeRange(e.start!, e.end!),
                          ?e.label,
                        ].join('  ·  '),
                      ),
                      onChanged: (on) => setState(
                        () => on == true
                            ? _picked.add(e.sessionId!)
                            : _picked.remove(e.sessionId),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: ready
                    ? () => Navigator.pop(context, (
                        sessionIds: _picked.toList(),
                        reason: reason,
                        note: _note.text.trim().isEmpty
                            ? null
                            : _note.text.trim(),
                      ))
                    : null,
                child: const Text('Tell the coaches'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
