// The small pieces of data the coach screens work with, read from Supabase.
// Each class turns one database row (a Map) into named fields, so the
// screens can say `group.name` instead of `row['name']`.

/// One of the signed-in person's roles in one club.
class Membership {
  Membership({
    required this.clubId,
    required this.clubName,
    required this.clubStatus,
    required this.role,
    required this.canCreateGroups,
    required this.canMoveSwimmers,
    this.createdAt,
  });

  factory Membership.fromRow(Map<String, dynamic> row) {
    final club = (row['clubs'] as Map?) ?? const {};
    return Membership(
      clubId: club['id'] as String? ?? '',
      clubName: club['name'] as String? ?? '',
      clubStatus: club['status'] as String? ?? 'pending',
      role: row['role'] as String? ?? '',
      canCreateGroups: row['can_create_groups'] == true,
      canMoveSwimmers: row['can_move_swimmers'] == true,
      createdAt: DateTime.tryParse(club['created_at'] as String? ?? ''),
    );
  }

  /// The same club after its name changed.
  Membership renamed(String name) => Membership(
    clubId: clubId,
    clubName: name,
    clubStatus: clubStatus,
    role: role,
    canCreateGroups: canCreateGroups,
    canMoveSwimmers: canMoveSwimmers,
    createdAt: createdAt,
  );

  final String clubId;
  final String clubName;
  final String clubStatus;
  final String role;
  final bool canCreateGroups;
  final bool canMoveSwimmers;

  /// When the club was registered, where that was asked for.
  final DateTime? createdAt;

  bool get isHeadCoach => role == 'head_coach';
  bool get isCoach => role == 'head_coach' || role == 'assistant_coach';
  bool get isPending => clubStatus == 'pending';

  /// The role of an admin of one of the club's extra organizations: they
  /// can look at the club but not change it.
  static const viewerRole = 'org_viewer';
  bool get isViewer => role == viewerRole;

  /// Create, edit and archive groups (head coach, or a switched-on assistant).
  bool get canManageGroups => isHeadCoach || canCreateGroups;

  /// Move swimmers between groups (head coach, or a switched-on assistant).
  bool get canMove => isHeadCoach || canMoveSwimmers;
}

/// A training group, like "Gold (level 3)".
class Group {
  Group({
    required this.id,
    required this.name,
    required this.level,
    this.colour,
    this.description,
    this.archived = false,
    this.leftOutOfAttendance = false,
  });

  factory Group.fromRow(Map<String, dynamic> row) => Group(
    id: row['id'] as String,
    name: row['name'] as String? ?? '',
    level: (row['level'] as num?)?.toInt() ?? 1,
    colour: row['colour'] as String?,
    description: row['description'] as String?,
    archived: row['archived_at'] != null,
    leftOutOfAttendance: row['left_out_of_attendance'] == true,
  );

  Group withLevel(int level) => Group(
    id: id,
    name: name,
    level: level,
    colour: colour,
    description: description,
    archived: archived,
    leftOutOfAttendance: leftOutOfAttendance,
  );

  final String id;
  final String name;
  final int level;
  final String? colour;
  final String? description;
  final bool archived;

  /// Swimmers in this group (e.g. Alumni / Masters) aren't in the
  /// leaderboards, the whole-club % or Team Rankings. They stay in the
  /// Hall of Fame and the reports.
  final bool leftOutOfAttendance;
}

/// A swimmer's record, kept by the coaches.
class Swimmer {
  Swimmer({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.birthDate,
    required this.gender,
    this.currentGroupId,
    this.hasLogin = false,
    this.userId,
    this.active = true,
    this.leftOn,
    this.nickname,
  });

  factory Swimmer.fromRow(Map<String, dynamic> row) => Swimmer(
    id: row['id'] as String,
    firstName: row['first_name'] as String? ?? '',
    lastName: row['last_name'] as String? ?? '',
    birthDate: DateTime.parse(row['birth_date'] as String),
    gender: row['gender'] as String? ?? 'female',
    currentGroupId: row['current_group_id'] as String?,
    hasLogin: row['user_id'] != null,
    userId: row['user_id'] as String?,
    active: row['status'] != 'left',
    leftOn: _date(row['left_on']),
    nickname: tidyNickname(row['nickname'] as String?),
  );

  final String id;
  final String firstName;
  final String lastName;
  final DateTime birthDate;
  final String gender;
  final String? currentGroupId;
  final bool hasLogin;

  /// The swimmer's own login, when they have one and the screen read it.
  final String? userId;

  /// False once the swimmer has left the club. Only filled in where the
  /// screen also reads the status column.
  final bool active;

  /// The day they left the club, where the screen read left_on.
  final DateTime? leftOn;

  /// What the club calls them, set by coaches; null when there is none.
  /// Results and attendance PDFs are matched on the real name only.
  final String? nickname;

  /// The real name, as printed on reports: "Ramon Miguel Silang".
  String get fullName => '$firstName $lastName';

  /// The name with the nickname, for page titles:
  /// 'Ramon Miguel "Monch" Silang'.
  String get displayName =>
      nickname == null ? fullName : '$firstName "$nickname" $lastName';

  /// How swimmers show in lists: 'Silang, Ramon Miguel "Monch"'.
  String get listName => withNickname(realListName, nickname);

  /// The list name without the nickname, for printed sheets.
  String get realListName => listNameOf(firstName, lastName);

  /// What search boxes look in: the real name and the nickname.
  String get searchName => nickname == null ? fullName : '$fullName $nickname';
}

/// The nickname without extra spaces, or null when it is empty.
String? tidyNickname(String? nickname) {
  final tidy = (nickname ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
  return tidy.isEmpty ? null : tidy;
}

/// Adds the nickname, if any, after a name.
String withNickname(String name, String? nickname) =>
    nickname == null ? name : '$name "$nickname"';

/// "Last, First Middle", as swimmers show in every list.
String listNameOf(String firstName, String lastName) {
  final first = firstName.trim();
  final last = lastName.trim();
  if (last.isEmpty) return first;
  if (first.isEmpty) return last;
  return '$last, $first';
}

/// True when every word typed in a search box is somewhere in the
/// swimmer's first, middle or last name or nickname, ignoring capitals. So "chan",
/// "anne" and "lopez mar" all find "Lopez, Marielle Anne T".
bool nameMatchesSearch(
  String search,
  String firstName,
  String lastName, [
  String? nickname,
]) {
  final name = '$firstName $lastName ${nickname ?? ''}'.toLowerCase();
  return search
      .toLowerCase()
      .split(RegExp(r'[\s,]+'))
      .where((w) => w.isNotEmpty)
      .every(name.contains);
}

/// A to Z by last name, then by first (and middle) name.
int compareNames(String aFirst, String aLast, String bFirst, String bLast) {
  final byLast = aLast.trim().toLowerCase().compareTo(
    bLast.trim().toLowerCase(),
  );
  return byLast != 0
      ? byLast
      : aFirst.trim().toLowerCase().compareTo(bFirst.trim().toLowerCase());
}

/// Sorts swimmers A to Z by last name.
int compareSwimmers(Swimmer a, Swimmer b) =>
    compareNames(a.firstName, a.lastName, b.firstName, b.lastName);

/// The columns the screens read from the swimmers table: all of them, so
/// the app also works before the "swimmer nicknames" SQL is run.
const swimmerColumns = '*';

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.parse(value as String);

int _minutes(Object? value) {
  final parts = (value as String).split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

/// One line of a group's weekly pattern, e.g. "Tue 6:00-7:00 AM".
class WeeklySession {
  WeeklySession({
    required this.id,
    required this.weekday,
    required this.start,
    required this.end,
    required this.startsOn,
    this.endsOn,
    this.label,
    this.venue,
    this.notes,
    this.forSelected = false,
    this.selectedFrom,
    Set<String>? swimmerIds,
  }) : swimmerIds = swimmerIds ?? {};

  factory WeeklySession.fromRow(Map<String, dynamic> row) => WeeklySession(
    id: row['id'] as String,
    weekday: (row['weekday'] as num).toInt(),
    start: _minutes(row['start_time']),
    end: _minutes(row['end_time']),
    startsOn: _date(row['starts_on'])!,
    endsOn: _date(row['ends_on']),
    label: row['label'] as String?,
    venue: row['venue'] as String?,
    notes: row['notes'] as String?,
    forSelected: row['for_selected'] == true,
    selectedFrom: _date(row['selected_from']),
  );

  final String id;
  final int weekday; // 1 = Monday ... 7 = Sunday
  final int start; // minutes after midnight
  final int end;
  final DateTime startsOn;
  final DateTime? endsOn;
  final String? label;
  final String? venue;
  final String? notes; // the coach's notes, seen by families

  /// True when only some swimmers in the group are expected (e.g. varsity
  /// AM sessions). [swimmerIds] are those swimmers (coaches only).
  final bool forSelected;
  final Set<String> swimmerIds; // ticked now (or from a later date)

  /// The first day the "some swimmers" rule counts.
  final DateTime? selectedFrom;
}

/// One real training session on one date.
class TrainingSession {
  TrainingSession({
    required this.id,
    required this.groupId,
    required this.date,
    required this.start,
    required this.end,
    this.label,
    this.venue,
    this.notes,
    this.cancelled = false,
    this.cancelReason,
    this.restDayId,
    this.oneOff = false,
    this.weeklySessionId,
    this.dayChanged = false,
  });

  factory TrainingSession.fromRow(Map<String, dynamic> row) => TrainingSession(
    id: row['id'] as String,
    groupId: row['group_id'] as String,
    date: _date(row['session_date'])!,
    start: _minutes(row['start_time']),
    end: _minutes(row['end_time']),
    label: row['label'] as String?,
    venue: row['venue'] as String?,
    notes: row['notes'] as String?,
    cancelled: row['status'] == 'cancelled',
    cancelReason: row['cancel_reason'] as String?,
    restDayId: row['rest_day_id'] as String?,
    oneOff: row['weekly_session_id'] == null,
    weeklySessionId: row['weekly_session_id'] as String?,
    dayChanged:
        row['added_by_day_change'] == true || row['before_day_change'] != null,
  );

  final String id;
  final String groupId;
  final DateTime date;
  final int start;
  final int end;
  final String? label;
  final String? venue;
  final String? notes;
  final bool cancelled;
  final String? cancelReason;
  final String? restDayId;
  final bool oneOff;

  /// The weekly line that made it; null for a one-off session.
  final String? weeklySessionId;

  /// Changed (or added) with "Change a day", so it can go back to usual.
  final bool dayChanged;
}

/// A rest day or break, for one group or (groupId null) the whole club.
class RestDay {
  RestDay({
    required this.id,
    required this.startDate,
    required this.endDate,
    required this.isBreak,
    this.groupId,
    this.title,
  });

  factory RestDay.fromRow(Map<String, dynamic> row) => RestDay(
    id: row['id'] as String,
    groupId: row['group_id'] as String?,
    startDate: _date(row['start_date'])!,
    endDate: _date(row['end_date'])!,
    isBreak: row['kind'] == 'break',
    title: row['title'] as String?,
  );

  final String id;
  final String? groupId;
  final DateTime startDate;
  final DateTime endDate;
  final bool isBreak;
  final String? title;

  String get name =>
      title?.isNotEmpty == true ? title! : (isBreak ? 'Break' : 'Rest day');
}

/// One line of a swimmer's own calendar (from swimmer_schedule).
class ScheduleEntry {
  ScheduleEntry({
    required this.date,
    required this.groupId,
    required this.groupName,
    required this.status,
    this.sessionId,
    this.start,
    this.end,
    this.label,
    this.venue,
    this.note,
    this.sessionNotes,
    this.isExtra = false,
  });

  factory ScheduleEntry.fromRow(Map<String, dynamic> row) => ScheduleEntry(
    date: _date(row['session_date'])!,
    groupId: row['group_id'] as String,
    groupName: row['group_name'] as String? ?? '',
    status: row['status'] as String? ?? 'scheduled',
    sessionId: row['session_id'] as String?,
    start: row['start_time'] == null ? null : _minutes(row['start_time']),
    end: row['end_time'] == null ? null : _minutes(row['end_time']),
    label: row['label'] as String?,
    venue: row['venue'] as String?,
    note: row['note'] as String?,
    sessionNotes: row['session_notes'] as String?,
    isExtra: row['is_extra'] == true,
  );

  final DateTime date;
  final String groupId;
  final String groupName;
  final String status; // scheduled, cancelled or rest
  final String? sessionId;
  final int? start;
  final int? end;
  final String? label;
  final String? venue;
  final String? note;
  final String? sessionNotes; // the coach's notes for the session
  final bool isExtra; // an extra (optional) session

  bool get isRest => status == 'rest';
  bool get isCancelled => status == 'cancelled';
}

/// One swimmer on a session's attendance list (from session_roster).
class RosterEntry {
  RosterEntry({
    required this.swimmerId,
    required this.firstName,
    required this.lastName,
    this.status,
    this.excuseReason,
    this.note,
    this.markedAt,
    this.markedBy,
  });

  factory RosterEntry.fromRow(Map<String, dynamic> row) => RosterEntry(
    swimmerId: row['swimmer_id'] as String,
    firstName: row['first_name'] as String? ?? '',
    lastName: row['last_name'] as String? ?? '',
    status: row['status'] as String?,
    excuseReason: row['excuse_reason'] as String?,
    note: row['note'] as String?,
    markedAt: row['marked_at'] == null
        ? null
        : DateTime.parse(row['marked_at'] as String).toLocal(),
    markedBy: row['marked_by_name'] as String?,
  );

  final String swimmerId;
  final String firstName;
  final String lastName;
  final String? status; // null = not marked yet
  final String? excuseReason;
  final String? note;
  final DateTime? markedAt;
  final String? markedBy;

  String get fullName => '$firstName $lastName';

  /// How the swimmer shows on the list: "Silang, Ramon Miguel".
  String get listName => listNameOf(firstName, lastName);
}

/// One session in the coach's attendance overview, with how many
/// swimmers are marked (from club_attendance_overview).
class SessionOverview {
  SessionOverview({
    required this.sessionId,
    required this.groupId,
    required this.groupName,
    required this.groupLevel,
    required this.date,
    required this.start,
    required this.end,
    required this.marked,
    required this.swimmers,
    this.groupColour,
    this.label,
    this.venue,
    this.cancelled = false,
    this.note,
    this.lastMarkedAt,
    this.lastMarkedBy,
  });

  factory SessionOverview.fromRow(Map<String, dynamic> row) => SessionOverview(
    sessionId: row['session_id'] as String,
    groupId: row['group_id'] as String,
    groupName: row['group_name'] as String? ?? '',
    groupLevel: (row['group_level'] as num?)?.toInt() ?? 1,
    groupColour: row['group_colour'] as String?,
    date: _date(row['session_date'])!,
    start: _minutes(row['start_time']),
    end: _minutes(row['end_time']),
    label: row['label'] as String?,
    venue: row['venue'] as String?,
    cancelled: row['status'] == 'cancelled',
    note: row['cancel_reason'] as String?,
    marked: (row['marked'] as num?)?.toInt() ?? 0,
    swimmers: (row['swimmers'] as num?)?.toInt() ?? 0,
    lastMarkedAt: row['last_marked_at'] == null
        ? null
        : DateTime.parse(row['last_marked_at'] as String).toLocal(),
    lastMarkedBy: row['last_marked_by'] as String?,
  );

  final String sessionId;
  final String groupId;
  final String groupName;
  final int groupLevel;
  final String? groupColour;
  final DateTime date;
  final int start;
  final int end;
  final String? label;
  final String? venue;
  final bool cancelled;
  final String? note; // cancel reason or rest day name
  final int marked; // swimmers with a mark
  final int swimmers; // swimmers in the group that day
  final DateTime? lastMarkedAt;
  final String? lastMarkedBy;

  bool get isMarked => marked > 0;
}

/// How many of each mark one swimmer got in one group's sessions over a
/// period (from club_attendance_summary). Used by the coach dashboard.
class AttendanceCountRow {
  AttendanceCountRow({
    required this.swimmerId,
    required this.swimmerName,
    required this.groupId,
    required this.groupName,
    required this.counts,
    this.groupLevel,
    this.groupColour,
    this.currentGroupId,
    this.currentGroupName,
    this.currentGroupLevel,
    this.currentGroupColour,
    this.active = true,
    this.groupLeftOut = false,
    this.currentGroupLeftOut = false,
    this.isExtra = false,
  });

  factory AttendanceCountRow.fromRow(Map<String, dynamic> row) =>
      AttendanceCountRow(
        swimmerId: row['swimmer_id'] as String,
        swimmerName: listNameOf(
          row['first_name'] as String? ?? '',
          row['last_name'] as String? ?? '',
        ),
        active: row['swimmer_status'] != 'left',
        currentGroupId: row['current_group_id'] as String?,
        currentGroupName: row['current_group_name'] as String?,
        currentGroupLevel: (row['current_group_level'] as num?)?.toInt(),
        currentGroupColour: row['current_group_colour'] as String?,
        groupId: row['group_id'] as String,
        groupName: row['group_name'] as String? ?? '',
        groupLevel: (row['group_level'] as num?)?.toInt(),
        groupColour: row['group_colour'] as String?,
        groupLeftOut: row['group_left_out'] == true,
        currentGroupLeftOut: row['current_group_left_out'] == true,
        isExtra: row['is_extra'] == true,
        counts: {
          for (final s in const [
            'present',
            'competition',
            'late',
            'early_up',
            'dnf',
            'absent',
            'excused',
          ])
            s: (row[s] as num?)?.toInt() ?? 0,
        },
      );

  final String swimmerId;
  final String swimmerName;
  final bool active;
  final String? currentGroupId;
  final String? currentGroupName;
  final int? currentGroupLevel;
  final String? currentGroupColour;
  final String groupId;
  final String groupName;
  final int? groupLevel;
  final String? groupColour;
  final bool groupLeftOut; // the session's group is left out of attendance
  final bool currentGroupLeftOut; // the swimmer's group is left out
  final bool isExtra; // marks at extra (optional) sessions, worth half
  final Map<String, int> counts; // status -> how many
}

/// One of a swimmer's attendance marks (from swimmer_attendance).
class AttendanceRecord {
  AttendanceRecord({
    required this.sessionId,
    required this.date,
    required this.start,
    required this.end,
    required this.groupName,
    required this.status,
    this.label,
    this.excuseReason,
    this.note,
    this.isExtra = false,
  });

  factory AttendanceRecord.fromRow(Map<String, dynamic> row) =>
      AttendanceRecord(
        sessionId: row['session_id'] as String,
        date: _date(row['session_date'])!,
        start: _minutes(row['start_time']),
        end: _minutes(row['end_time']),
        label: row['label'] as String?,
        groupName: row['group_name'] as String? ?? '',
        status: row['status'] as String,
        excuseReason: row['excuse_reason'] as String?,
        note: row['note'] as String?,
        isExtra: row['is_extra'] == true,
      );

  final String sessionId;
  final DateTime date;
  final int start;
  final int end;
  final String? label;
  final String groupName;
  final String status;
  final String? excuseReason;
  final String? note; // for coaches and the swimmer's parents
  final bool isExtra; // an extra (optional) session, worth half
}

/// Who a meet is for, going by its name: 'male' when it clearly says boys
/// only ("ALL BOYS", "Boys only"), 'female' for girls only, else
/// 'everyone'. The database has the same rule (meet_for_from_name in
/// meets_for_boys_or_girls.sql).
String meetForFromName(String name) {
  bool has(String pattern) =>
      RegExp(pattern, caseSensitive: false).hasMatch(name);
  if (has(r'\b(mixed|co-?ed)\b')) return 'everyone';
  if (has(r'\b(all|only)[\s-]*boys\b|\bboys[\s-]*only\b')) {
    return has(r'\b(girls?|womens?|womans?|females?|ladies)\b')
        ? 'everyone'
        : 'male';
  }
  if (has(r'\b(all|only)[\s-]*girls\b|\bgirls[\s-]*only\b')) {
    return has(r'\b(boys?|mens?|mans?|males?)\b') ? 'everyone' : 'female';
  }
  return 'everyone';
}

/// An event like a swim meet, for the whole club or some groups. Read from
/// the events table (coaches) or from swimmer_events (families).
class ClubEvent {
  ClubEvent({
    required this.id,
    required this.title,
    required this.kind,
    required this.startDate,
    required this.endDate,
    this.start,
    this.end,
    this.venue,
    this.course,
    this.notes,
    this.link,
    this.updatedAt,
    this.wholeClub = true,
    this.groupIds = const [],
    this.cancelsTraining = false,
    this.meetFor = 'everyone',
    this.signUpBy,
    this.signUpRemindDays = const [3, 1],
    this.signUpAlertAt,
  });

  factory ClubEvent.fromRow(Map<String, dynamic> row) => ClubEvent(
    id: (row['id'] ?? row['event_id']) as String,
    title: row['title'] as String? ?? '',
    kind: row['kind'] as String? ?? 'other',
    startDate: _date(row['start_date'])!,
    endDate: _date(row['end_date'])!,
    start: row['start_time'] == null ? null : _minutes(row['start_time']),
    end: row['end_time'] == null ? null : _minutes(row['end_time']),
    venue: row['venue'] as String?,
    course: row['course'] as String?,
    notes: row['notes'] as String?,
    link: row['link'] as String?,
    updatedAt: row['updated_at'] == null
        ? null
        : DateTime.parse(row['updated_at'] as String).toLocal(),
    wholeClub: row['whole_club'] != false,
    groupIds: [
      for (final g in (row['event_groups'] as List?) ?? const [])
        (g as Map)['group_id'] as String,
    ],
    cancelsTraining: ((row['rest_days'] as List?) ?? const []).isNotEmpty,
    meetFor: row['kind'] != 'meet'
        ? 'everyone'
        : row.containsKey('meet_for')
        ? row['meet_for'] as String? ?? 'everyone'
        // Before the meets_for_boys_or_girls.sql update: go by the name.
        : meetForFromName(row['title'] as String? ?? ''),
    signUpBy: _date(row['sign_up_by']),
    signUpRemindDays: [
      for (final d in (row['sign_up_remind_days'] as List?) ?? const [3, 1])
        (d as num).toInt(),
    ],
    signUpAlertAt: row['sign_up_alert_at'] == null
        ? null
        : DateTime.parse(row['sign_up_alert_at'] as String).toLocal(),
  );

  final String id;
  final String title;
  final String kind; // meet, social or other
  final DateTime startDate;
  final DateTime endDate;
  final int? start; // minutes after midnight; null = all day
  final int? end;
  final String? venue;
  final String? course; // lcm or scm, meets only
  final String? notes;
  final String? link;
  final DateTime? updatedAt; // null = never edited
  final bool wholeClub;
  final List<String> groupIds; // when not for the whole club
  final bool cancelsTraining;
  final String meetFor; // everyone, male or female
  final DateTime? signUpBy; // the last day to sign up, meets only
  final List<int> signUpRemindDays; // days before signUpBy
  final DateTime? signUpAlertAt; // when families were last asked to sign up

  bool get allDay => start == null;

  /// The web link, when it is a web address that can be opened.
  Uri? get webLink {
    final uri = Uri.tryParse(link?.trim() ?? '');
    final web = uri != null && (uri.isScheme('https') || uri.isScheme('http'));
    return web && uri.host.isNotEmpty ? uri : null;
  }

  /// "Boys only" or "Girls only"; null when it is for everyone.
  String? get onlyLabel => switch (meetFor) {
    'male' => 'Boys only',
    'female' => 'Girls only',
    _ => null,
  };

  /// Whether a swimmer of this [gender] can be in it.
  bool isFor(String gender) => meetFor == 'everyone' || meetFor == gender;
}

/// The columns the coach screens read for events.
const eventColumns = '*, event_groups(group_id), rest_days(id)';

/// One swim: a time a coach entered for a swimmer in one event, or an
/// unofficial time a parent typed in ([official] false).
class SwimResult {
  SwimResult({
    required this.id,
    required this.swimmerId,
    required this.course,
    required this.stroke,
    required this.distance,
    required this.timeCs,
    required this.meetName,
    required this.date,
    this.endDate,
    this.eventId,
    this.createdAt,
    this.official = true,
    this.enteredByName,
  });

  factory SwimResult.fromRow(Map<String, dynamic> row) => SwimResult(
    id: row['id'] as String,
    swimmerId: row['swimmer_id'] as String,
    course: row['course'] as String,
    stroke: row['stroke'] as String,
    distance: (row['distance'] as num).toInt(),
    timeCs: (row['time_cs'] as num).toInt(),
    meetName: row['meet_name'] as String? ?? '',
    date: _date(row['swim_date'])!,
    endDate: _date(row['end_date']),
    eventId: row['event_id'] as String?,
    createdAt: row['created_at'] == null
        ? null
        : DateTime.parse(row['created_at'] as String).toLocal(),
  );

  final String id;
  final String swimmerId;
  final String course; // lcm or scm
  final String stroke; // free, back, breast, fly or im
  final int distance; // metres
  final int timeCs; // hundredths of a second: 1:05.42 = 6542
  final String meetName;
  final DateTime date;

  /// The meet's last day, for a meet over several days (from a PDF).
  final DateTime? endDate;
  final String? eventId; // the meet in Events, if one was picked
  final DateTime? createdAt;

  /// The event this swim was in, e.g. 100 Free.
  SwimEvent get event => SwimEvent(stroke, distance);

  /// False for a time a parent typed in. Unofficial times never count
  /// for personal bests, Team Rankings or the Hall of Fame.
  final bool official;

  /// For an unofficial time: the parent who typed it in.
  final String? enteredByName;

  /// A row of unofficial_times (a parent-entered time).
  factory SwimResult.fromUnofficialRow(Map<String, dynamic> row) => SwimResult(
    id: row['id'] as String,
    swimmerId: row['swimmer_id'] as String,
    course: row['course'] as String,
    stroke: row['stroke'] as String,
    distance: (row['distance'] as num).toInt(),
    timeCs: (row['time_cs'] as num).toInt(),
    meetName: row['meet_name'] as String? ?? '',
    date: _date(row['swim_date'])!,
    createdAt: row['created_at'] == null
        ? null
        : DateTime.parse(row['created_at'] as String).toLocal(),
    official: false,
    enteredByName: row['entered_by_name'] as String?,
  );
}

/// A teammate's new best time, with the high fives it got (from
/// club_new_bests).
class NewBest {
  const NewBest({
    required this.resultId,
    required this.swimmerName,
    required this.course,
    required this.event,
    required this.timeCs,
    required this.droppedCs,
    required this.meetName,
    required this.date,
    this.claps = 0,
    this.fires = 0,
    this.mine,
    this.isMe = false,
  });

  factory NewBest.fromRow(Map<String, dynamic> row) => NewBest(
    resultId: row['result_id'] as String,
    swimmerName: '${row['first_name'] ?? ''} ${row['last_name'] ?? ''}'.trim(),
    course: row['course'] as String,
    event: SwimEvent(row['stroke'] as String, (row['distance'] as num).toInt()),
    timeCs: (row['time_cs'] as num).toInt(),
    droppedCs: (row['dropped_cs'] as num).toInt(),
    meetName: row['meet_name'] as String? ?? '',
    date: _date(row['swim_date'])!,
    claps: (row['claps'] as num?)?.toInt() ?? 0,
    fires: (row['fires'] as num?)?.toInt() ?? 0,
    mine: row['my_kind'] as String?,
    isMe: row['is_me'] == true,
  );

  final String resultId;
  final String swimmerName;
  final String course; // lcm or scm
  final SwimEvent event;
  final int timeCs;

  /// How much faster than their best before that meet, in hundredths.
  final int droppedCs;
  final String meetName;
  final DateTime date;
  final int claps;
  final int fires;

  /// What the signed-in swimmer gave: 'clap', 'fire' or null.
  final String? mine;

  /// The signed-in swimmer's own time: they can see its high fives only.
  final bool isMe;

  /// The same time after the signed-in swimmer gives [kind] (null takes
  /// theirs back).
  NewBest withMine(String? kind) {
    int count(String k, int n) => n - (mine == k ? 1 : 0) + (kind == k ? 1 : 0);
    return NewBest(
      resultId: resultId,
      swimmerName: swimmerName,
      course: course,
      event: event,
      timeCs: timeCs,
      droppedCs: droppedCs,
      meetName: meetName,
      date: date,
      claps: count('clap', claps),
      fires: count('fire', fires),
      mine: kind,
      isMe: isMe,
    );
  }
}

/// The columns the screens read for parent-entered (unofficial) times.
const unofficialTimeColumns =
    'id, swimmer_id, course, stroke, distance, time_cs, meet_name, '
    'swim_date, created_at, entered_by_name';

/// The columns the screens read for swim times.
const swimResultColumns =
    'id, swimmer_id, course, stroke, distance, time_cs, meet_name, '
    'swim_date, end_date, event_id, created_at';

/// A swimming event like 100 Free (stroke and distance, any course).
class SwimEvent {
  const SwimEvent(this.stroke, this.distance);
  final String stroke;
  final int distance;

  /// "100 Free", "200 IM".
  String get label =>
      '$distance ${switch (stroke) {
        'free' => 'Free',
        'back' => 'Back',
        'breast' => 'Breast',
        'fly' => 'Fly',
        'im' => 'IM',
        _ => stroke,
      }}';

  @override
  bool operator ==(Object other) =>
      other is SwimEvent &&
      other.stroke == stroke &&
      other.distance == distance;

  @override
  int get hashCode => Object.hash(stroke, distance);

  @override
  String toString() => label;
}

/// One line of the Hall of Fame: a swimmer's best time in one event,
/// ranked against the rest of the club. [age] is empty for the all-time
/// list; otherwise it is the swimmer's age on Dec 31 of the year of the
/// swim.
class TeamRecord {
  TeamRecord({
    required this.course,
    required this.event,
    required this.gender,
    required this.age,
    required this.place,
    required this.swimmerId,
    required this.swimmerName,
    required this.timeCs,
    required this.meetName,
    required this.date,
    this.endDate,
  });

  factory TeamRecord.fromRow(Map<String, dynamic> row) => TeamRecord(
    course: row['course'] as String,
    event: SwimEvent(row['stroke'] as String, (row['distance'] as num).toInt()),
    gender: row['gender'] as String,
    age: (row['age'] as num?)?.toInt(),
    place: (row['place'] as num).toInt(),
    swimmerId: row['swimmer_id'] as String,
    swimmerName: row['swimmer_name'] as String? ?? '',
    timeCs: (row['time_cs'] as num).toInt(),
    meetName: row['meet_name'] as String? ?? '',
    date: _date(row['swim_date'])!,
    endDate: _date(row['end_date']),
  );

  final String course; // lcm or scm
  final SwimEvent event;
  final String gender; // male or female
  final int? age;
  final int place; // 1, 2, 2, 3: tied times share a place
  final String swimmerId;
  final String swimmerName;
  final int timeCs;
  final String meetName;
  final DateTime date;
  final DateTime? endDate;
}

/// One relay in the Hall of Fame.
class RelayRecord {
  RelayRecord({
    this.id = '',
    required this.course,
    required this.stroke,
    required this.distance,
    required this.legDistance,
    required this.gender,
    required this.place,
    required this.timeCs,
    required this.meetName,
    required this.date,
    this.endDate,
    this.swimmers = const [],
    this.swimmerIds = const [],
    this.team = '',
    this.category,
  });

  factory RelayRecord.fromRow(Map<String, dynamic> row) => RelayRecord(
    id: row['relay_id'] as String? ?? '',
    course: row['course'] as String,
    stroke: relayStroke(row['stroke'] as String),
    distance: (row['distance'] as num).toInt(),
    legDistance: (row['leg_distance'] as num).toInt(),
    gender: row['gender'] as String,
    place: (row['place'] as num).toInt(),
    timeCs: (row['time_cs'] as num).toInt(),
    meetName: row['meet_name'] as String? ?? '',
    date: _date(row['swim_date'])!,
    endDate: _date(row['end_date']),
    swimmers: [for (final s in (row['swimmers'] as List?) ?? []) s as String],
    team: row['relay_letter'] as String? ?? '',
    category: row['category'] as String?,
  );

  /// '12U' (12 & Under) or '13O' (13 & Over), from the age tag of the
  /// relay's event ([relayAgeCategory]). Null when not known.
  final String? category;

  /// The relay team: "A" in a club's Hall of Fame, "Club A" in a school's.
  final String team;

  final String id; // the relay's id, for coaches fixing its type
  final String course; // lcm or scm
  final String stroke; // free, medley, back, breast or fly
  final int distance; // the whole relay: 200 for 4 x 50
  final int legDistance;
  final String gender; // male, female or mixed
  final int place;
  final int timeCs;
  final String meetName;
  final DateTime date;
  final DateTime? endDate;

  /// The relay swimmers in order. Empty when the results didn't list them.
  final List<String> swimmers;

  /// The app's swimmer id for each leg, in order (null for a swimmer who
  /// isn't in the app). Only filled in by [RelayRecord.fromRelayRow].
  final List<String?> swimmerIds;

  /// One row read straight from relay_results, with its relay_legs
  /// (see [relayResultColumns]). The place is 0 until it is ranked.
  factory RelayRecord.fromRelayRow(Map<String, dynamic> row) {
    final legs = [
      for (final l in (row['relay_legs'] as List?) ?? const [])
        l as Map<String, dynamic>,
    ]..sort((a, b) => (a['leg'] as num).compareTo(b['leg'] as num));
    return RelayRecord(
      id: row['id'] as String? ?? '',
      course: row['course'] as String,
      stroke: relayStroke(row['stroke'] as String),
      distance: (row['distance'] as num).toInt(),
      legDistance: (row['leg_distance'] as num).toInt(),
      gender: row['gender'] as String,
      place: 0,
      timeCs: (row['time_cs'] as num).toInt(),
      meetName: row['meet_name'] as String? ?? '',
      date: _date(row['swim_date'])!,
      endDate: _date(row['end_date']),
      swimmers: [for (final l in legs) l['printed_name'] as String? ?? ''],
      swimmerIds: [for (final l in legs) l['swimmer_id'] as String?],
      category: relayAgeCategory(row['age_group'] as String?),
    );
  }

  /// The same relay with another place and swimmer names.
  RelayRecord ranked(int place, List<String> names) => RelayRecord(
    id: id,
    course: course,
    stroke: stroke,
    distance: distance,
    legDistance: legDistance,
    gender: gender,
    place: place,
    timeCs: timeCs,
    meetName: meetName,
    date: date,
    endDate: endDate,
    swimmers: names,
    swimmerIds: swimmerIds,
    category: category,
  );

  /// "4x50 Freestyle Relay", "4x100 Medley Relay".
  String get label => relayEventName(stroke, distance, legDistance);
}

/// The relay age categories: (value, label).
const relayCategories = [('12U', '12 & Under'), ('13O', '13 & Over')];

/// A relay's age category from the age tag at the start of its event
/// name in the results: '12U' when the tag's top age is 12 or less
/// ("10&U", "12&U", "7-10", "8 & Under"), else '13O' ("13&O", "11&O",
/// "13&U", "11-14", or no tag). The same rule as relay_age_category in
/// the database.
String relayAgeCategory(String? ageGroup) {
  final tag = (ageGroup ?? '').toLowerCase();
  int? top;
  final under = RegExp(r'(\d+)\s*(?:&|and)?\s*(?:u\b|under)').firstMatch(tag);
  if (under != null) {
    top = int.parse(under.group(1)!);
  } else {
    final range = RegExp(r'\d+\s*-\s*(\d+)').firstMatch(tag);
    if (range != null) top = int.parse(range.group(1)!);
  }
  return top != null && top <= 12 ? '12U' : '13O';
}

/// Relays are only Freestyle or Medley. Some results PDFs call a medley
/// relay "Backstroke Relay" or "Breaststroke Relay", so anything that
/// isn't free counts as medley.
String relayStroke(String stroke) => stroke == 'free' ? 'free' : 'medley';

/// A relay's legs and leg distance: (4, 50) for 4x50. A leg is 25, 50,
/// 100 or 200 m, with 4 to 8 legs; anything else (a misread like 12 legs
/// of 8 m) falls back to 4 legs.
(int, int) relayLegs(int distance, int legDistance) {
  const legLengths = [25, 50, 100, 200];
  if (legLengths.contains(legDistance) && distance % legDistance == 0) {
    final legs = distance ~/ legDistance;
    if (legs >= 4 && legs <= 8) return (legs, legDistance);
  }
  return (4, distance ~/ 4);
}

/// How a relay is named in the app: "4x50 Freestyle Relay",
/// "4x100 Medley Relay". [legDistance] 0 means "not known", then the
/// relay is taken to have 4 legs.
String relayEventName(String stroke, int distance, int legDistance) {
  final (legs, leg) = relayLegs(distance, legDistance);
  final name = switch (stroke) {
    'free' => 'Freestyle',
    'medley' => 'Medley',
    'back' => 'Backstroke',
    'breast' => 'Breaststroke',
    'fly' => 'Butterfly',
    _ => stroke,
  };
  return '${legs}x$leg $name Relay';
}

/// The columns the dashboard reads from relay_results, with the legs.
const relayResultColumns =
    'id, course, stroke, distance, leg_distance, gender, age_group, time_cs, '
    'meet_name, swim_date, end_date, relay_legs(leg, swimmer_id, printed_name)';

/// One line of a season leaderboard (season_attendance_leaderboard or
/// season_improvement_leaderboard). While a coach has hidden the names,
/// swimmers and parents get no [swimmerName], [swimmerId] or [groupName].
class LeaderboardRow {
  LeaderboardRow({
    required this.place,
    this.swimmerId,
    this.swimmerName,
    this.groupName,
    this.gender,
    this.onTime = 0,
    this.counted = 0,
    this.percent = 0,
    this.points = 0,
    this.meets = 0,
    this.improvedSwims = 0,
  });

  factory LeaderboardRow.fromRow(Map<String, dynamic> row) => LeaderboardRow(
    place: (row['place'] as num).toInt(),
    swimmerId: row['swimmer_id'] as String?,
    swimmerName: row['swimmer_name'] as String?,
    groupName: row['group_name'] as String?,
    gender: row['gender'] as String?,
    onTime: (row['on_time'] as num?)?.toDouble() ?? 0,
    counted: (row['counted'] as num?)?.toDouble() ?? 0,
    percent: (row['percent'] as num?)?.toDouble() ?? 0,
    points: (row['points'] as num?)?.toDouble() ?? 0,
    meets: (row['meets'] as num?)?.toInt() ?? 0,
    improvedSwims: (row['improved_swims'] as num?)?.toInt() ?? 0,
  );

  final int place;
  final String? swimmerId;
  final String? swimmerName;
  final String? groupName;

  /// male or female, for the Boys / Girls switch. Sent even while the
  /// names are hidden. Empty before the leaderboard_gender.sql update.
  final String? gender;

  // Attendance board.
  // Extra sessions add half to each, so these can end in .5.
  final double onTime; // Present + Competition
  final double counted; // sessions that count (all but Excused)
  final double percent;

  // Most improved board.
  final double points;
  final int meets;
  final int improvedSwims;

  bool get nameHidden => swimmerName == null;

  /// The same place and scores with no name, id or group.
  LeaderboardRow withoutName() => withPlace(place, keepName: false);

  /// The same line at another [place] (for the Boys / Girls lists).
  LeaderboardRow withPlace(int place, {bool keepName = true}) => LeaderboardRow(
    place: place,
    swimmerId: keepName ? swimmerId : null,
    swimmerName: keepName ? swimmerName : null,
    groupName: keepName ? groupName : null,
    gender: gender,
    onTime: onTime,
    counted: counted,
    percent: percent,
    points: points,
    meets: meets,
    improvedSwims: improvedSwims,
  );
}

/// Leaderboard lines from the database, ready to show. While the names
/// are hidden for the awards, only coaches keep them (blurred, tap to
/// reveal). Everyone else gets no names, even if the database sent them:
/// the superadmin's "View as" parent/swimmer preview reads with the
/// superadmin login, which does get names, and must look like a real
/// parent's screen.
List<LeaderboardRow> leaderboardRows(
  List rows, {
  required bool namesHidden,
  required bool isCoach,
}) => [
  for (final r in rows)
    if (namesHidden && !isCoach)
      LeaderboardRow.fromRow(r).withoutName()
    else
      LeaderboardRow.fromRow(r),
];

/// Whether the database sent genders (the leaderboard_gender.sql update
/// has been run). Until then the Boys / Girls switch stays hidden.
bool leaderboardHasGenders(List rows) =>
    rows.any((r) => r is Map && r['gender'] != null);

/// Who a leaderboard shows: everyone, boys only or girls only.
enum BoardGender { combined, boys, girls }

/// The lines for [who], placed again within that list: same score = same
/// place, and the next place isn't skipped (1, 2, 2, 3). Attendance ties
/// go by percent then on-time sessions, like the database; most improved
/// by points. [rows] must already be in place order.
List<LeaderboardRow> leaderboardFor(
  List<LeaderboardRow> rows,
  BoardGender who, {
  required bool improved,
}) {
  if (who == BoardGender.combined) return rows;
  final want = who == BoardGender.boys ? 'male' : 'female';
  final out = <LeaderboardRow>[];
  Object? lastScore;
  var place = 0;
  for (final r in rows) {
    if (r.gender != want) continue;
    final score = improved ? '${r.points}' : '${r.percent}|${r.onTime}';
    if (score != lastScore) {
      place++;
      lastScore = score;
    }
    out.add(r.withPlace(place));
  }
  return out;
}
