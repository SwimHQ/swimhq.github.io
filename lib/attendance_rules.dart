/// A club's attendance rules: its goal, when coaches are reminded, what Late, Early-Up and Did not finish count
/// for, which marks and Excused reasons its coaches use, and for how long
/// assistant coaches can change attendance. The database uses the same
/// numbers (club_attendance_rules).
library;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'widgets/common.dart' show db;

/// One reason for Excused. The [key] is what is saved with a mark.
typedef ExcuseReason = ({String key, String label, bool on});

/// The marks a club can turn off and set a worth for.
const partMarks = ['late', 'early_up', 'dnf'];

/// What such a mark can count for.
const markWorths = [0.0, 0.25, 0.5, 0.75, 1.0];

/// The keys for reasons a club adds itself.
const ownReasonKeys = ['own_1', 'own_2', 'own_3'];

class AttendanceRules {
  const AttendanceRules({
    this.worth = const {'late': 0.5, 'early_up': 0.5, 'dnf': 0.5},
    this.marksOff = const {},
    this.reasons = const [
      (key: 'medical', label: 'Medical', on: true),
      (key: 'school', label: 'School', on: true),
      (key: 'family', label: 'Family', on: true),
    ],
    this.editDays = 7,
    this.goal = 70,
    this.reminderHour = 19,
  });

  factory AttendanceRules.fromRow(Map<String, dynamic> row) => AttendanceRules(
    worth: {
      for (final m in partMarks) m: (row['${m}_worth'] as num).toDouble(),
    },
    marksOff: {for (final m in row['marks_off'] as List) m as String},
    reasons: [
      for (final r in row['reasons'] as List)
        (
          key: r['key'] as String,
          label: r['label'] as String,
          on: r['on'] as bool,
        ),
    ],
    editDays: (row['edit_days'] as num).toInt(),
    // Not there until attendance_goal_and_reminder.sql is run.
    goal: (row['goal'] as num? ?? 70).toInt(),
    reminderHour: row.containsKey('reminder_hour')
        ? (row['reminder_hour'] as num?)?.toInt()
        : 19,
  );

  Map<String, dynamic> toJson() => {
    for (final m in partMarks) '${m}_worth': worth[m],
    'marks_off': marksOff.toList(),
    'reasons': [
      for (final r in reasons) {'key': r.key, 'label': r.label, 'on': r.on},
    ],
    'edit_days': editDays,
  };

  /// The rules every club starts with.
  static const standard = AttendanceRules();

  /// Late, Early-Up and Did not finish: from 0 to 1 session.
  final Map<String, double> worth;

  /// Marks the coaches can't pick any more. Old ones stay.
  final Set<String> marksOff;
  final List<ExcuseReason> reasons;

  /// Assistant coaches can change attendance for this many days.
  final int editDays;

  /// Attendance below this percentage is shown in red.
  final int goal;

  /// The hour (0 to 23) coaches are reminded of sessions without
  /// attendance. Null: no reminder.
  final int? reminderHour;

  /// Points for one mark. Null for Excused, which is left out.
  double? points(String status) => switch (status) {
    'present' || 'competition' => 1,
    'absent' => 0,
    _ => worth[status],
  };

  /// The reasons to choose from, by key.
  List<String> get reasonKeys => [
    for (final r in reasons)
      if (r.on) r.key,
  ];

  /// "Medical", or the club's own name for it.
  String reasonLabel(String key) {
    for (final r in reasons) {
      if (r.key == key) return r.label;
    }
    return switch (key) {
      'medical' => 'Medical',
      'school' => 'School',
      'family' => 'Family',
      _ => 'Other',
    };
  }

  /// "count as half" when the marks in use all count the same, or
  /// "count in part".
  String get partCounts {
    final used = _used.map((m) => worth[m]!).toSet();
    return used.length == 1
        ? 'count ${_asWords(used.single)}'
        : 'count in part';
  }

  /// "Late, Early-Up and Did not finish count as half." or "Late counts as
  /// 75%, Early-Up as half and Did not finish as zero."
  String get partSentence {
    final used = _used;
    final names = [for (final m in used) _names[m]!];
    if (used.map((m) => worth[m]).toSet().length == 1) {
      return '${_join(names)} ${used.length == 1 ? 'counts' : 'count'} '
          '${_asWords(worth[used.first]!)}.';
    }
    return '${_join([for (final (i, m) in used.indexed) '${_names[m]}${i == 0 ? ' counts' : ''} ${_asWords(worth[m]!)}'])}.';
  }

  /// All three when a club uses none: old marks still count.
  List<String> get _used {
    final used = [
      for (final m in partMarks)
        if (!marksOff.contains(m)) m,
    ];
    return used.isEmpty ? partMarks : used;
  }

  static const _names = {
    'late': 'Late',
    'early_up': 'Early-Up',
    'dnf': 'Did not finish',
  };

  static String _join(List<String> parts) => parts.length == 1
      ? parts.single
      : '${parts.take(parts.length - 1).join(', ')} and ${parts.last}';

  // ---------- The rules of the club that is open ----------

  static final List<String> _open = [];
  static final Map<String, AttendanceRules> _known = {};

  /// The rules of the club on screen. The usual ones until they are read:
  /// screens that count marks wait for [ready] first.
  static AttendanceRules get shown => _known[_open.lastOrNull] ?? standard;

  /// A club's screens opened: its rules are used until [leave].
  static void enter(String clubId) {
    _open.add(clubId);
    _known.remove(clubId); // read it again, a coach may have changed it
  }

  static void leave(String clubId) {
    final i = _open.lastIndexOf(clubId);
    if (i >= 0) _open.removeAt(i);
  }

  static final Map<String, Future<AttendanceRules>> _loading = {};

  /// Waits until the rules of the club on screen are read.
  static Future<void> ready() async {
    final club = _open.lastOrNull;
    if (club != null && !_known.containsKey(club)) await load(club);
  }

  /// Reads a club's rules (once, when several screens ask together).
  static Future<AttendanceRules> load(String clubId) =>
      _loading[clubId] ??= _read(clubId).whenComplete(() {
        _loading.remove(clubId);
      });

  static Future<AttendanceRules> _read(String clubId) async {
    try {
      final rows = await db
          .from('club_attendance_rules')
          .select()
          .eq('club_id', clubId);
      return _known[clubId] = rows.isEmpty
          ? standard
          : AttendanceRules.fromRow(rows.first);
    } on PostgrestException catch (e) {
      // The SQL update hasn't been run yet.
      if (e.code == 'PGRST205' || e.code == '42P01') {
        return _known[clubId] = standard;
      }
      rethrow;
    }
  }

  /// Saves a club's rules (head coach only).
  static Future<void> save(String clubId, AttendanceRules rules) async {
    await db.rpc(
      'set_attendance_rules',
      params: {
        'p_club_id': clubId,
        'p_rules': rules.toJson(),
        'p_goal': rules.goal,
        'p_reminder_hour': rules.reminderHour,
      },
    );
    _known[clubId] = rules;
  }
}

/// "as half", "in full", "as zero" or "as 75%".
String _asWords(double worth) => switch (worth) {
  0 => 'as zero',
  0.5 => 'as half',
  1 => 'in full',
  _ => 'as ${(worth * 100).round()}%',
};

/// "Nothing", "Half a session"... for a list to pick from.
String worthLabel(double worth) => switch (worth) {
  0 => 'Nothing',
  0.25 => 'A quarter',
  0.5 => 'Half',
  0.75 => 'Three quarters',
  _ => 'A full session',
};
