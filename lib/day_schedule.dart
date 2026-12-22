import 'logic.dart';
import 'models.dart';

/// "Change a training day": the training of every group on one day, as the
/// coach is changing it. Nothing is saved until [dayPlan] is sent to the
/// database.

/// How far ahead a day can be changed (sessions are made 90 days ahead).
DateTime lastChangeableDay([DateTime? today]) {
  final t = dateOnly(today);
  return DateTime(t.year, t.month, t.day + 90);
}

/// One session of a group on that day.
class DaySlot {
  /// A session already on the calendar.
  DaySlot.existing(TrainingSession this.saved, {this.someOnly = false})
    : start = saved.start,
      end = saved.end,
      label = saved.label,
      venue = saved.venue,
      notes = saved.notes,
      off = saved.cancelled;

  /// A session the coach is adding.
  DaySlot.added({
    required this.start,
    required this.end,
    this.label,
    this.venue,
    this.notes,
  }) : saved = null,
       someOnly = false,
       off = false;

  /// As it is on the calendar now. Null for a session being added.
  final TrainingSession? saved;

  /// Only for some ticked swimmers (e.g. varsity AM), not the whole group.
  final bool someOnly;

  int start;
  int end;
  String? label;
  String? venue;
  String? notes;

  /// No training: cancelled already, or about to be.
  bool off;

  bool get changed {
    final s = saved;
    if (s == null) return true;
    if (off != s.cancelled) return true;
    return !off &&
        (start != s.start ||
            end != s.end ||
            label != s.label ||
            venue != s.venue ||
            notes != s.notes);
  }

  /// Moves the start and keeps the session as long as it was.
  void moveStart(int minutes) {
    final length = end - start;
    start = minutes;
    if (length > 0) end = (minutes + length).clamp(0, 23 * 60 + 59);
  }
}

/// One group's sessions on that day.
class GroupDay {
  GroupDay(this.group, this._saved, {this.someOnlyLines = const {}}) {
    undo();
  }
  final Group group;
  final List<TrainingSession> _saved;

  /// The weekly lines that are only for some swimmers.
  final Set<String> someOnlyLines;

  List<DaySlot> slots = [];

  /// Forgets what the coach changed for this group.
  void undo() => slots = [
    for (final s in _saved)
      DaySlot.existing(s, someOnly: someOnlyLines.contains(s.weeklySessionId)),
  ];

  bool get changed => slots.any((s) => s.changed);
  bool get hasTraining => slots.any((s) => !s.off);
  bool get hasMistake => slots.any((s) => !s.off && s.end <= s.start);

  /// Was changed earlier with "Change a day" and saved.
  bool get savedChange => _saved.any((s) => s.dayChanged);

  /// Takes a session off this day. One not saved yet just goes away.
  void remove(DaySlot slot) {
    if (slot.saved == null) {
      slots.remove(slot);
    } else {
      slot.off = true;
    }
  }

  void removeAll() {
    for (final s in [...slots]) {
      remove(s);
    }
  }

  /// Makes this the group's only session that day. An empty name, pool or
  /// notes keeps what the group's session has.
  void setOnly({
    required int start,
    required int end,
    String? label,
    String? venue,
    String? notes,
  }) {
    // Change the group's own session if there is one, so its details stay
    // and families don't see one cancelled and another added.
    DaySlot? keep;
    for (final s in slots) {
      if (!s.off && !s.someOnly) {
        keep = s;
        break;
      }
    }
    for (final s in [...slots]) {
      if (s != keep) remove(s);
    }
    if (keep == null) {
      slots.add(
        DaySlot.added(
          start: start,
          end: end,
          label: label,
          venue: venue,
          notes: notes,
        ),
      );
      return;
    }
    keep
      ..start = start
      ..end = end
      ..label = label ?? keep.label
      ..venue = venue ?? keep.venue
      ..notes = notes ?? keep.notes;
  }

  void setPool(String venue) {
    for (final s in slots) {
      if (!s.off) s.venue = venue;
    }
  }
}

/// The groups that "for all groups" buttons fill in: not the ones left out
/// of attendance (e.g. Alumni) unless they train that day.
Iterable<GroupDay> bulkGroups(Iterable<GroupDay> days) =>
    days.where((d) => !d.group.leftOutOfAttendance || d.hasTraining);

/// What to send to the database: only the groups and sessions that changed.
List<Map<String, dynamic>> dayPlan(Iterable<GroupDay> days) => [
  for (final d in days)
    if (d.changed)
      {
        'group_id': d.group.id,
        'cancel': [
          for (final s in d.slots)
            if (s.changed && s.off) s.saved!.id,
        ],
        'sessions': [
          for (final s in d.slots)
            if (s.changed && !s.off)
              {
                if (s.saved != null) 'id': s.saved!.id,
                'start': dbTime(s.start),
                'end': dbTime(s.end),
                'label': s.label,
                'venue': s.venue,
                'notes': s.notes,
              },
        ],
      },
];
