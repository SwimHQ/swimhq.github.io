import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import 'brand_parts.dart';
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

/// Goes up when someone reports or takes back a "Can't make it", so every
/// page showing training loads it again.
final absencesChanged = ValueNotifier<int>(0);

/// For anything that shows who can't make training: loads it again after
/// a change on another tab.
mixin AbsenceReload<T extends StatefulWidget> on State<T> {
  /// Load it again (this is called inside setState).
  void loadAbsences();

  void _onAbsence() => setState(() {
    loadAbsences();
  });

  @override
  void initState() {
    super.initState();
    absencesChanged.addListener(_onAbsence);
  }

  @override
  void dispose() {
    absencesChanged.removeListener(_onAbsence);
    super.dispose();
  }
}

/// One swimmer's coming training, and what was already reported by session
/// id. No [absences] (null) means it can't be reported yet.
typedef SwimmerTraining = ({
  Swimmer swimmer,
  List<ScheduleEntry> entries,
  Map<String, Absence>? absences,
});

/// A session that can still be missed. [name] says whose it is, when a
/// parent has more than one child.
typedef MissableSession = ({
  String swimmerId,
  String? name,
  ScheduleEntry entry,
});

/// The sessions still to come that nobody has reported yet, soonest first.
List<MissableSession> missableSessions(List<SwimmerTraining> trainings) =>
    [
      for (final t in trainings)
        if (t.absences case final absences?)
          for (final e in t.entries)
            if (canReportAbsence(e) && !absences.containsKey(e.sessionId))
              (
                swimmerId: t.swimmer.id,
                name: trainings.length > 1 ? t.swimmer.firstName : null,
                entry: e,
              ),
    ]..sort(
      byDayThenStart(
        (m) => m.entry.date.millisecondsSinceEpoch,
        (m) => m.entry.start,
      ),
    );

/// What was picked in "Can't make it": the session ids of each swimmer.
typedef CantMakeIt = ({
  Map<String, List<String>> sessions,
  String reason,
  String? note,
});

/// Asks which of [sessions] will be missed, and why. With [pickFirst] the
/// soonest one is already ticked. [bySwimmer]: the swimmer fills it in, so
/// it says their parents hear about it. Null = closed.
Future<CantMakeIt?> showCantMakeIt(
  BuildContext context, {
  required List<MissableSession> sessions,
  bool pickFirst = false,
  bool bySwimmer = false,
}) => showModalBottomSheet<CantMakeIt>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => CantMakeItSheet(
    sessions: sessions,
    pickFirst: pickFirst,
    bySwimmer: bySwimmer,
  ),
);

/// Asks what will be missed and tells the coaches. When a swimmer does it,
/// the server also alerts their parents (Miguel, 2026-12-30).
Future<void> reportCantMakeIt(
  BuildContext context,
  List<SwimmerTraining> trainings, {
  bool pickFirst = false,
}) async {
  final me = db.auth.currentUser?.id;
  final bySwimmer = me != null && trainings.any((t) => t.swimmer.userId == me);
  final picked = await showCantMakeIt(
    context,
    sessions: missableSessions(trainings),
    pickFirst: pickFirst,
    bySwimmer: bySwimmer,
  );
  if (picked == null || !context.mounted) return;
  await runAction(
    context,
    () async {
      try {
        for (final MapEntry(key: swimmerId, value: ids)
            in picked.sessions.entries) {
          await db.rpc(
            'report_absence',
            params: {
              'p_swimmer_id': swimmerId,
              'p_session_ids': ids,
              'p_reason': picked.reason,
              'p_note': picked.note,
            },
          );
        }
      } finally {
        // Also when only the first child went through.
        absencesChanged.value++;
      }
    },
    done: bySwimmer
        ? 'Sent. Your parents get an alert, and the coaches will see this when '
              'they take attendance.'
        : 'The coaches will see this when they take attendance.',
  );
}

/// Takes back a "Can't make it".
Future<void> takeBackCantMakeIt(
  BuildContext context,
  String swimmerId,
  ScheduleEntry e,
) async {
  final ok = await runAction(
    context,
    () => db.rpc(
      'cancel_absence',
      params: {'p_swimmer_id': swimmerId, 'p_session_id': e.sessionId},
    ),
    done: 'Taken back. Training is on as usual.',
  );
  if (ok) absencesChanged.value++;
}

/// The form behind the "Can't make it" button: tick the sessions, pick a
/// reason, add a message if you like, send.
class CantMakeItSheet extends StatefulWidget {
  const CantMakeItSheet({
    super.key,
    required this.sessions,
    this.pickFirst = false,
    this.bySwimmer = false,
  });
  final List<MissableSession> sessions;
  final bool pickFirst;
  final bool bySwimmer;

  @override
  State<CantMakeItSheet> createState() => _CantMakeItSheetState();
}

class _CantMakeItSheetState extends State<CantMakeItSheet> {
  /// How many sessions show before "Show more", so the reason stays near.
  static const _first = 5;

  late final Set<MissableSession> _picked = {
    if (widget.pickFirst) ?widget.sessions.firstOrNull,
  };
  bool _showAll = false;
  String? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Map<String, List<String>> _bySwimmer() {
    final out = <String, List<String>>{};
    for (final m in _picked) {
      (out[m.swimmerId] ??= []).add(m.entry.sessionId!);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final reason = _reason;
    final ready = _picked.isNotEmpty && reason != null;
    final shown = _showAll
        ? widget.sessions
        : widget.sessions.take(_first).toList();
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
                      '${widget.bySwimmer ? 'Your parents get an alert with '
                                'your reason and message. ' : ''}'
                      'Only the coaches and your family see this. The coach '
                      'decides if it counts as excused.',
                      style: muted,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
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
                  for (final m in shown)
                    CheckboxListTile(
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _picked.contains(m),
                      title: Text(
                        [
                          ?m.name,
                          formatDayShort(m.entry.date),
                          timeRange(m.entry.start!, m.entry.end!),
                          ?m.entry.label,
                        ].join('  ·  '),
                        style: text.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      onChanged: (on) => setState(
                        () => on == true ? _picked.add(m) : _picked.remove(m),
                      ),
                    ),
                  if (widget.sessions.length > shown.length)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: TextButton.icon(
                          onPressed: () => setState(() => _showAll = true),
                          icon: const Icon(Icons.expand_more),
                          label: Text(
                            'Show more days '
                            '(${widget.sessions.length - shown.length})',
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Text('Reason', style: text.titleSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ButtonRow<String>(
                      options: [
                        for (final r in excuseReasons) (r, excuseLabel(r)),
                      ],
                      selected: reason,
                      onSelected: (r) => setState(() => _reason = r),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: TextField(
                      controller: _note,
                      maxLength: 200,
                      minLines: 1,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: widget.bySwimmer
                            ? 'Message (optional)'
                            : 'Message to the coaches (optional)',
                        helperText: 'No need to share medical details.',
                      ),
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
                        sessions: _bySwimmer(),
                        reason: reason,
                        note: _note.text.trim().isEmpty
                            ? null
                            : _note.text.trim(),
                      ))
                    : null,
                child: Text(
                  widget.bySwimmer
                      ? 'Tell coaches and parents'
                      : 'Tell the coaches',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
