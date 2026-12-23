import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';

Group g(String name, int level, {bool archived = false}) =>
    Group(id: name, name: name, level: level, archived: archived);

AttendanceRecord mark(DateTime date, String status, {bool extra = false}) =>
    AttendanceRecord(
      sessionId: '$date',
      date: date,
      start: 16 * 60,
      end: 18 * 60,
      groupName: 'Seniors',
      status: status,
      isExtra: extra,
    );

void main() {
  test('formatDateRange', () {
    expect(formatDateRange(DateTime(2026, 10, 2), null), '2 Oct 2026');
    expect(
      formatDateRange(DateTime(2026, 10, 2), DateTime(2026, 10, 2)),
      '2 Oct 2026',
    );
    expect(
      formatDateRange(DateTime(2026, 10, 2), DateTime(2026, 10, 4)),
      '2-4 Oct 2026',
    );
    expect(
      formatDateRange(DateTime(2026, 9, 30), DateTime(2026, 10, 2)),
      '30 Sep - 2 Oct 2026',
    );
    expect(
      formatDateRange(DateTime(2026, 12, 30), DateTime(2027, 1, 1)),
      '30 Dec 2026 - 1 Jan 2027',
    );
  });

  test('age counts whole years and waits for the birthday', () {
    final birth = DateTime(2014, 6, 15);
    expect(ageOn(birth, DateTime(2026, 6, 14)), 11);
    expect(ageOn(birth, DateTime(2026, 6, 15)), 12);
    expect(ageOn(birth, DateTime(2026, 12, 31)), 12);
  });

  test('dates are written for people and for the database', () {
    expect(formatDate(DateTime(2026, 11, 26)), '26 Nov 2026');
    expect(dbDate(DateTime(2026, 3, 5)), '2026-03-05');
  });

  final groups = [
    g('Bronze', 1),
    g('Silver A', 2),
    g('Silver B', 2),
    g('Gold', 3),
    g('Senior', 5),
    g('Old', 4, archived: true),
  ];

  test('groups are listed top level first, archived left out', () {
    expect(sortGroups(groups).map((x) => x.name), [
      'Senior',
      'Gold',
      'Silver A',
      'Silver B',
      'Bronze',
    ]);
  });

  test('move up finds the next level, skipping gaps and archived groups', () {
    expect(groupsOneUp(groups[3], groups).map((x) => x.name), ['Senior']);
    expect(groupsOneUp(groups[0], groups).map((x) => x.name), [
      'Silver A',
      'Silver B',
    ]);
    expect(groupsOneUp(groups[4], groups), isEmpty);
  });

  test('move down finds the next level below', () {
    expect(groupsOneDown(groups[3], groups).map((x) => x.name), [
      'Silver A',
      'Silver B',
    ]);
    expect(groupsOneDown(groups[1], groups).map((x) => x.name), ['Bronze']);
    expect(groupsOneDown(groups[0], groups), isEmpty);
  });

  test('session times are shown the way coaches write them', () {
    expect(parseDbTime('16:30:00'), 990);
    expect(dbTime(390), '06:30');
    expect(formatTime(0), '12:00 AM');
    expect(formatTime(12 * 60 + 5), '12:05 PM');
    expect(timeRange(16 * 60 + 30, 19 * 60), '4:30-7:00 PM');
    expect(timeRange(11 * 60, 13 * 60), '11:00 AM-1:00 PM');
  });

  test('days are written short, Monday first', () {
    expect(weekdayShort(1), 'Mon');
    expect(weekdayShort(7), 'Sun');
    expect(formatDayShort(DateTime(2026, 11, 27)), 'Fri 27 Nov');
  });

  // ---------- Attendance ----------

  test(
    'attendance scoring: present 1, late/early-up/DNF half, excused left out',
    () {
      final s = AttendanceSummary([
        'present',
        'present',
        'late',
        'early_up',
        'dnf',
        'absent',
        'excused',
      ]);
      expect(s.counted, 6);
      expect(s.points, 3.5);
      expect(s.percent, 58);
      expect(s.count('excused'), 1);
      expect(AttendanceSummary(['excused']).percent, isNull);
      expect(AttendanceSummary(['present', 'late']).percent, 75);
      expect(AttendanceSummary(['competition', 'absent']).percent, 50);
      expect(attendancePoints('competition'), 1);
    },
  );

  test('extra sessions: half if they come, not counted if they miss it', () {
    final day = DateTime(2026, 12, 1);
    final normal = [
      for (var i = 0; i < 8; i++) mark(day, 'present'),
      for (var i = 0; i < 2; i++) mark(day, 'absent'),
    ];
    expect(AttendanceSummary.of(normal).percent, 80);

    final came = AttendanceSummary.of([
      ...normal,
      mark(day, 'present', extra: true),
      mark(day, 'late', extra: true), // still came: the same half
    ]);
    expect((came.points, came.counted, came.percent), (9, 11, 82));
    expect((came.marks, came.extras), (12, 2));
    expect(attendedLine(came), '9 / 11 training days attended');
    expect(
      trainedLine(came),
      'Trained 10 of 12 · Late / Early-Up count as half · 2 extra (half each)',
    );

    final missed = AttendanceSummary.of([
      ...normal,
      mark(day, 'absent', extra: true),
      mark(day, 'excused', extra: true),
    ]);
    expect((missed.points, missed.counted, missed.percent), (8, 10, 80));
    expect(missed.count('absent'), 2);
  });

  test('extra sessions never lower the On time only percentage', () {
    final s = AttendanceSummary(const [], true)
      ..add('present', times: 4)
      ..add('late', extra: true)
      ..add('present', extra: true);
    expect((s.points, s.counted, s.percent), (4.5, 4.5, 100));
  });

  test('the coach summary counts rows of extra sessions as half', () {
    AttendanceCountRow row(Map<String, dynamic> counts, {bool? extra}) =>
        AttendanceCountRow.fromRow({
          'swimmer_id': 'a',
          'first_name': 'Ana',
          'last_name': 'Lee',
          'group_id': 'g',
          'group_name': 'Seniors',
          'is_extra': ?extra,
          ...counts,
        });
    final data = AttendanceDashboardData([
      row({'present': 8, 'absent': 2}, extra: false),
      row({'present': 2}, extra: true),
    ]);
    expect(data.club.percent, 82);
    expect(data.swimmers.single.summary.count('present'), 10);
    // Before the database update there is no is_extra: counted as before.
    final before = AttendanceDashboardData([
      row({'present': 1, 'absent': 1}),
    ]);
    expect(before.club.percent, 50);
  });

  test('dashboard periods start on Monday, the 1st, and 1 January', () {
    final sat = DateTime(2026, 11, 28); // a Saturday
    expect(dashboardPeriodStart('week', sat), DateTime(2026, 11, 23));
    expect(
      dashboardPeriodStart('week', DateTime(2026, 11, 23)),
      DateTime(2026, 11, 23),
    );
    expect(dashboardPeriodStart('month', sat), DateTime(2026, 11, 1));
    expect(dashboardPeriodStart('season', sat), DateTime(2026, 1, 1));
  });

  test('dashboard months go back a month at a time', () {
    final today = DateTime(2026, 11, 29);
    expect(dashboardMonth(0, today), (DateTime(2026, 11, 1), today));
    expect(dashboardMonth(1, today), (
      DateTime(2026, 10, 1),
      DateTime(2026, 10, 31),
    ));
    expect(dashboardMonth(9, today), (
      DateTime(2026, 2, 1),
      DateTime(2026, 2, 28),
    ));
    expect(dashboardMonth(11, today), (
      DateTime(2025, 12, 1),
      DateTime(2025, 12, 31),
    ));
    expect(monthLabel(DateTime(2026, 10, 1)), 'October 2026');
  });

  test('dashboard adds up groups and lists lowest swimmers first', () {
    AttendanceCountRow row(
      String swimmer,
      String group,
      int level,
      Map<String, int> counts, {
      bool active = true,
    }) => AttendanceCountRow(
      swimmerId: swimmer,
      swimmerName: swimmer,
      groupId: group,
      groupName: group,
      groupLevel: level,
      currentGroupId: 'Gold',
      currentGroupName: 'Gold',
      counts: counts,
      active: active,
    );
    final data = AttendanceDashboardData([
      row('Ana', 'Gold', 3, {'present': 4}),
      row('Ben', 'Gold', 3, {'present': 1, 'absent': 1, 'late': 2}),
      // Ben also swam two sessions in Silver before moving up.
      row('Ben', 'Silver', 2, {'absent': 2}),
      row('Cy', 'Silver', 2, {'excused': 3}), // nothing that counts
      row('Dee', 'Silver', 2, {'absent': 5}, active: false), // left
    ]);
    expect(data.club.percent, 40); // 6 points from 15 marks that count
    expect([for (final g in data.groups) g.name], ['Gold', 'Silver']);
    expect(data.groups.first.summary.percent, 75); // 6 of 8
    expect(data.groups.last.summary.percent, 0);
    // Cy has only Excused marks and Dee has left, so neither is listed.
    expect([for (final s in data.swimmers) s.name], ['Ben', 'Ana']);
    expect(data.swimmers.first.summary.percent, 33); // 2 of 6
    expect(data.swimmers.first.groupName, 'Gold');
    expect(AttendanceDashboardData([]).isEmpty, isTrue);
  });

  test(
    'dashboard shows 3 highest and 3 lowest, never the same swimmer twice',
    () {
      AttendanceCountRow row(String name, int present, int absent) =>
          AttendanceCountRow(
            swimmerId: name,
            swimmerName: name,
            groupId: 'g',
            groupName: 'g',
            counts: {'present': present, 'absent': absent},
          );
      List<String> names(List<AttendanceRate> list) => [
        for (final r in list) r.name,
      ];
      final eight = AttendanceDashboardData([
        for (var i = 0; i < 8; i++) row('S$i', i, 8 - i),
      ]);
      expect(names(eight.highest()), ['S7', 'S6', 'S5']);
      expect(names(eight.lowest()), ['S0', 'S1', 'S2']);
      final four = AttendanceDashboardData([
        for (var i = 0; i < 4; i++) row('S$i', i, 4 - i),
      ]);
      expect(names(four.lowest()), ['S0', 'S1']);
      expect(names(four.highest()), ['S3', 'S2']);
      final one = AttendanceDashboardData([row('Solo', 1, 0)]);
      expect(names(one.lowest()), ['Solo']);
      expect(one.highest(), isEmpty);
    },
  );

  test('groups left out of attendance are not ranked or in the club %', () {
    final data = AttendanceDashboardData([
      AttendanceCountRow(
        swimmerId: 'ana',
        swimmerName: 'Ana',
        groupId: 'gold',
        groupName: 'Gold',
        counts: {'present': 1, 'absent': 1},
      ),
      AttendanceCountRow(
        swimmerId: 'old',
        swimmerName: 'Old Timer',
        groupId: 'masters',
        groupName: 'Alumni / Masters',
        groupLeftOut: true,
        currentGroupLeftOut: true,
        counts: {'present': 4},
      ),
      // Moved to Masters after swimming with Gold: Gold marks still count
      // for the club, but they aren't ranked any more.
      AttendanceCountRow(
        swimmerId: 'ben',
        swimmerName: 'Ben',
        groupId: 'gold',
        groupName: 'Gold',
        currentGroupLeftOut: true,
        counts: {'absent': 2},
      ),
    ]);
    expect(data.swimmers.map((s) => s.name), ['Ana']);
    expect(data.club.percent, 25);
    expect(data.groups.map((g) => g.name), ['Alumni / Masters', 'Gold']);
    final onlyMasters = AttendanceDashboardData([
      AttendanceCountRow(
        swimmerId: 'old',
        swimmerName: 'Old Timer',
        groupId: 'masters',
        groupName: 'Alumni / Masters',
        groupLeftOut: true,
        currentGroupLeftOut: true,
        counts: {'present': 4},
      ),
    ]);
    expect(onlyMasters.isEmpty, isFalse);
    expect(onlyMasters.club.percent, isNull);
  });

  test('swimmers with only a few marks are not ranked', () {
    AttendanceCountRow row(String name, Map<String, int> counts) =>
        AttendanceCountRow(
          swimmerId: name,
          swimmerName: name,
          groupId: 'g',
          groupName: 'g',
          counts: counts,
        );
    final data = AttendanceDashboardData([
      row('Yuri', {'present': 1}), // 1 of 1 = 100%, but only 1 mark
      for (var i = 0; i < 6; i++) row('S$i', {'present': 10 + i, 'absent': 5}),
    ]);
    expect(data.minMarksToRank, 8); // middle swimmer has 17 marks
    expect(data.highest().map((s) => s.name), ['S5', 'S4', 'S3']);
    expect(data.lowest().map((s) => s.name), ['S0', 'S1', 'S2']);
    // Still in See all.
    expect(data.highestFirst.first.name, 'Yuri');
  });

  test('Late / Early-Up filter and breakdown', () {
    AttendanceCountRow row(String name, Map<String, int> counts) =>
        AttendanceCountRow(
          swimmerId: name,
          swimmerName: name,
          groupId: 'g',
          groupName: 'g',
          counts: counts,
        );
    final data = AttendanceDashboardData([
      row('Ana', {'present': 20, 'late': 3, 'early_up': 1, 'absent': 2}),
      row('Ben', {'present': 10, 'early_up': 2}),
      row('Cy', {'present': 10, 'late': 1}),
      row('Dee', {'present': 10}),
    ]);
    List<String> names(String which) => [
      for (final s in data.lateOrEarlyUp(which)) s.name,
    ];
    expect(names('both'), ['Ana', 'Ben', 'Cy']);
    expect(names('late'), ['Ana', 'Cy']);
    expect(names('early_up'), ['Ben', 'Ana']);
    final ana = data.swimmers.firstWhere((s) => s.name == 'Ana').summary;
    expect(marksBreakdown(ana), 'Present 20 · Late 3 · Early-Up 1 · Absent 2');
    expect(trainedCount(ana), 24);
    expect(
      trainedLine(ana),
      'Trained 24 of 26 · Late / Early-Up count as half',
    );
    expect(ana.percent, 85); // 22 of 26
    final dee = data.swimmers.firstWhere((s) => s.name == 'Dee').summary;
    expect(trainedLine(dee), 'Trained 10 of 10');
  });

  test('On time only: Late / Early-Up count as missed, counts unchanged', () {
    AttendanceCountRow row(String name, Map<String, int> counts) =>
        AttendanceCountRow(
          swimmerId: name,
          swimmerName: name,
          groupId: 'g',
          groupName: 'g',
          counts: counts,
        );
    final rows = [
      row('Ana', {'present': 6, 'late': 4}), // 80% all, 60% on time
      row('Ben', {'present': 7, 'absent': 3}), // 70% both ways
      row('Cy', {'present': 9, 'excused': 2, 'absent': 1}), // 90% both
    ];
    final all = AttendanceDashboardData(rows);
    final onTime = AttendanceDashboardData(rows, onTimeOnly: true);
    expect(all.highestFirst.map((s) => s.name), ['Cy', 'Ana', 'Ben']);
    expect(onTime.highestFirst.map((s) => s.name), ['Cy', 'Ben', 'Ana']);
    final ana = onTime.highestFirst.last.summary;
    expect(ana.percent, 60);
    expect(ana.count('late'), 4);
    expect(trainedLine(ana), 'On time 6 of 10 · Trained 10');
    expect(all.club.percent, 80); // 24 of 30
    expect(onTime.club.percent, 73); // 22 of 30
    expect(onTime.lateOrEarlyUp().map((s) => s.name), ['Ana']);
  });

  test('combine groups into one result', () {
    AttendanceCountRow row(
      String name,
      String group,
      Map<String, int> counts, {
      bool leftOut = false,
    }) => AttendanceCountRow(
      swimmerId: name,
      swimmerName: name,
      groupId: group,
      groupName: group,
      groupLeftOut: leftOut,
      counts: counts,
    );
    final rows = [
      row('Ana', 'Seniors', {'present': 8, 'absent': 2}),
      row('Ben', 'Juniors 2', {'present': 4, 'late': 2, 'absent': 4}),
      row('Cy', 'Devs 1', {'present': 10}),
      row('Old', 'Masters', {'present': 1, 'absent': 1}, leftOut: true),
    ];
    final both = AttendanceDashboardData(
      rows,
      groupIds: {'Seniors', 'Juniors 2'},
    );
    expect(both.club.percent, 65); // 13 of 20
    expect(both.groups.map((g) => g.name), ['Juniors 2', 'Seniors']);
    expect(both.highestFirst.map((s) => s.name), ['Ana', 'Ben']);
    final onTime = AttendanceDashboardData(
      rows,
      onTimeOnly: true,
      groupIds: {'Seniors', 'Juniors 2'},
    );
    expect(onTime.club.percent, 60); // 12 of 20
    // A left-out group counts when picked on purpose.
    expect(
      AttendanceDashboardData(rows, groupIds: {'Masters'}).club.percent,
      50,
    );
    // Empty = whole club (Masters left out).
    expect(
      AttendanceDashboardData(rows, groupIds: {}).club.percent,
      77,
    ); // 23 of 30
  });

  test('dashboard ties go to whoever has more sessions marked', () {
    AttendanceCountRow row(String name, int present, int absent) =>
        AttendanceCountRow(
          swimmerId: name,
          swimmerName: name,
          groupId: 'g',
          groupName: 'g',
          counts: {'present': present, 'absent': absent},
        );
    List<String> names(List<AttendanceRate> list) => [
      for (final r in list) r.name,
    ];
    final data = AttendanceDashboardData([
      row('Yurri', 1, 0),
      row('Titus', 4, 0),
      row('Sofia', 1, 0),
      row('Ana', 0, 1),
      row('Ben', 0, 4),
      row('Cy', 0, 1),
    ]);
    expect(names(data.highest()), ['Titus', 'Sofia', 'Yurri']);
    expect(names(data.lowest()), ['Ben', 'Ana', 'Cy']);
  });

  test('coaches can mark for 7 days, then only the head coach', () {
    final today = DateTime(2026, 11, 26);
    bool can(DateTime d, {bool head = false}) =>
        canMarkAttendance(d, isHeadCoach: head, today: today);
    expect(can(DateTime(2026, 11, 26)), isTrue);
    expect(can(DateTime(2026, 11, 19)), isTrue);
    expect(can(DateTime(2026, 11, 18)), isFalse);
    expect(can(DateTime(2026, 11, 18), head: true), isTrue);
    expect(can(DateTime(2026, 11, 27), head: true), isFalse);
  });

  test(
    'needs attendance: started, not cancelled, not marked, has swimmers',
    () {
      SessionOverview s(
        String id,
        DateTime date,
        int start, {
        int marked = 0,
        int swimmers = 10,
        bool cancelled = false,
      }) => SessionOverview(
        sessionId: id,
        groupId: 'g',
        groupName: 'Gold',
        groupLevel: 3,
        date: date,
        start: start,
        end: start + 60,
        marked: marked,
        swimmers: swimmers,
        cancelled: cancelled,
      );
      final now = DateTime(2026, 11, 26, 9, 0);
      final list = needsAttendance([
        s('yesterday', DateTime(2026, 11, 25), 990),
        s('this-morning', DateTime(2026, 11, 26), 360),
        s('this-evening', DateTime(2026, 11, 26), 990),
        s('done', DateTime(2026, 11, 24), 990, marked: 8),
        s('cancelled', DateTime(2026, 11, 23), 990, cancelled: true),
        s('empty-group', DateTime(2026, 11, 23), 990, swimmers: 0),
      ], now: now);
      expect(list.map((x) => x.sessionId), ['this-morning', 'yesterday']);
    },
  );

  test('attendance letters and names', () {
    expect(attendanceStatuses.map(attendanceLetter).join(), 'PCALUDE');
    expect(attendanceLabel('competition'), 'Competition');
    expect(attendanceLabel('early_up'), 'Early-Up');
    expect(excuseReasons.map(excuseLabel), ['Medical', 'School', 'Family']);
  });

  ClubEvent ev(DateTime a, DateTime b, {int? start, int? end, DateTime? up}) =>
      ClubEvent(
        id: 'e',
        title: 'Champs',
        kind: 'meet',
        startDate: a,
        endDate: b,
        start: start,
        end: end,
        updatedAt: up,
      );

  test('event dates and times are written for people', () {
    final sat = DateTime(2026, 12, 12);
    final sun = DateTime(2026, 12, 13);
    expect(eventWhen(ev(sat, sat)), 'Sat 12 Dec');
    expect(eventWhen(ev(sat, sun)), 'Sat 12 - Sun 13 Dec');
    expect(
      eventWhen(ev(DateTime(2026, 12, 31), DateTime(2027, 1, 1))),
      'Thu 31 Dec - Fri 1 Jan',
    );
    expect(
      eventWhen(ev(sat, sat, start: 7 * 60, end: 18 * 60)),
      'Sat 12 Dec, 7:00 AM-6:00 PM',
    );
    expect(
      eventWhen(ev(sat, sun, start: 7 * 60, end: 18 * 60)),
      'Sat 12 - Sun 13 Dec, from 7:00 AM',
    );
  });

  test('an edited event shows as updated for 3 days', () {
    final now = DateTime(2026, 12, 10, 12);
    final day = DateTime(2026, 12, 20);
    expect(recentlyUpdated(ev(day, day), now: now), isFalse);
    expect(
      recentlyUpdated(ev(day, day, up: DateTime(2026, 12, 8, 12)), now: now),
      isTrue,
    );
    expect(
      recentlyUpdated(ev(day, day, up: DateTime(2026, 12, 7, 11)), now: now),
      isFalse,
    );
  });

  test('event labels and map links', () {
    expect(eventKinds.map(eventKindLabel), ['Meet', 'Social', 'Other']);
    expect(courseLabel('lcm'), 'LCM (50 m)');
    expect(
      mapsLink('Rizal Memorial Pool').toString(),
      'https://www.google.com/maps/search/?api=1&query=Rizal+Memorial+Pool',
    );
  });

  test('events read from the coach table and from swimmer_events', () {
    final coach = ClubEvent.fromRow({
      'id': 'e1',
      'title': 'Party',
      'kind': 'social',
      'start_date': '2026-12-20',
      'end_date': '2026-12-20',
      'start_time': '18:00:00',
      'end_time': '21:00:00',
      'whole_club': false,
      'event_groups': [
        {'group_id': 'g1'},
      ],
      'rest_days': [
        {'id': 'r1'},
      ],
    });
    expect(coach.start, 18 * 60);
    expect(coach.wholeClub, isFalse);
    expect(coach.groupIds, ['g1']);
    expect(coach.cancelsTraining, isTrue);
    final family = ClubEvent.fromRow({
      'event_id': 'e2',
      'title': 'Champs',
      'kind': 'meet',
      'start_date': '2026-12-12',
      'end_date': '2026-12-13',
      'course': 'lcm',
    });
    expect(family.id, 'e2');
    expect(family.allDay, isTrue);
    expect(family.cancelsTraining, isFalse);
  });

  test('coaches in charge are written with first names', () {
    expect(coachesInCharge([]), '');
    expect(coachesInCharge(['Miguel Ibazeta']), 'Coach Miguel');
    expect(
      coachesInCharge(['Miguel Ibazeta', 'Jhazee Santos']),
      'Coach Miguel and Coach Jhazee',
    );
    expect(
      coachesInCharge(['Ana Cruz', 'Cy Lee', '  ']),
      'Coach Ana, Coach Cy and Coach',
    );
  });

  test('attendanceByPeriod splits the season into weeks and months', () {
    final today = DateTime(2026, 11, 29); // a Sunday
    final marks = [
      mark(DateTime(2026, 1, 1), 'present'), // Thu, first (short) week
      mark(DateTime(2026, 1, 5), 'late'), // Mon, second week
      mark(DateTime(2026, 1, 6), 'absent'),
      mark(DateTime(2026, 11, 24), 'competition'),
      mark(DateTime(2026, 11, 25), 'excused'),
    ];

    final weeks = attendanceByPeriod(marks, 'week', today);
    expect(weeks.first.start, DateTime(2026, 1, 1));
    expect(weeks.first.end, DateTime(2026, 1, 4));
    expect(weeks.first.summary.percent, 100);
    expect(weeks[1].start, DateTime(2026, 1, 5));
    expect(weeks[1].summary.percent, 25); // late 0.5 + absent 0 of 2
    expect(weeks[2].summary.percent, isNull); // no marks: a gap
    expect(weeks.last.start, DateTime(2026, 11, 23));
    expect(weeks.last.end, today);
    expect(weeks.last.summary.percent, 100); // excused not counted
    expect(weeks.last.longLabel('week'), 'Week of 23 Nov');

    final months = attendanceByPeriod(marks, 'month', today);
    expect(months.length, 11);
    expect(months.first.summary.percent, 50); // 1.5 of 3
    expect(months[5].summary.percent, isNull);
    expect(months.last.end, today);
    expect(months.last.shortLabel('month'), 'Nov');
    expect(months.last.longLabel('month'), 'November 2026');
  });
}
