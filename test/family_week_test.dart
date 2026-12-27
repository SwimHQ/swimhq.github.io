import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/family_week.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/widgets/swimmer_events.dart';

// The row of seven days on Home, and other small sums behind the parents'
// and swimmers' pages.

ScheduleEntry _session(int day, {String status = 'scheduled'}) => ScheduleEntry(
  date: DateTime(2026, 12, day),
  groupId: 'g',
  groupName: 'Seniors',
  status: status,
  sessionId: 's$day',
  start: 990,
  end: 1140,
);

ClubEvent _event(
  String id,
  DateTime from, [
  DateTime? to,
]) => ClubEvent.fromRow({
  'id': id,
  'title': id,
  'kind': 'meet',
  'start_date':
      '${from.year}-${from.month}-${from.day.toString().padLeft(2, '0')}',
  'end_date':
      '${(to ?? from).year}-${(to ?? from).month}-${(to ?? from).day.toString().padLeft(2, '0')}',
});

SwimResult _swim(int time, DateTime date, {String course = 'lcm'}) =>
    SwimResult(
      id: '$time',
      swimmerId: 's',
      course: course,
      stroke: 'free',
      distance: 50,
      timeCs: time,
      meetName: 'Sample Cup',
      date: date,
    );

void main() {
  final tuesday = DateTime(2026, 12, 15);
  final week = swimmerWeek(
    today: tuesday,
    schedule: [
      _session(14),
      _session(15),
      _session(17),
      _session(18, status: 'cancelled'),
    ],
    marks: [
      AttendanceRecord.fromRow({
        'session_id': 's14',
        'session_date': '2026-12-14',
        'start_time': '16:30:00',
        'end_time': '19:00:00',
        'status': 'present',
      }),
    ],
    meets: [_event('Cup', DateTime(2026, 12, 19), DateTime(2026, 12, 20))],
  );

  test('a week from Monday to Sunday', () {
    expect(week.first.date, DateTime(2026, 12, 14));
    expect(
      [for (final d in week) d.kind],
      [
        DayKind.attended,
        DayKind.training,
        DayKind.free,
        DayKind.training,
        DayKind.cancelled,
        DayKind.meet,
        DayKind.meet,
      ],
    );
  });

  test('the rest of the week in words', () {
    expect(
      weekNote(week, tuesday),
      'Training today and Thu. No training Fri: cancelled. '
      'Meet Sat and Sun.',
    );
    expect(weekNote(const [], tuesday), 'Nothing more this week.');
  });

  test('how much faster a best was than the one before it', () {
    final best = _swim(3140, DateTime(2026, 12, 12));
    final results = [
      best,
      _swim(3380, DateTime(2026, 3, 1)),
      _swim(3202, DateTime(2026, 11, 8)),
      _swim(3000, DateTime(2026, 6, 1), course: 'scm'),
    ];
    expect(fasterThanBefore(results, best), 62);
    expect(fasterThanBefore([best], best), isNull);
  });

  test('children share one list of events, each event once', () {
    final both = _event('Party', DateTime(2026, 12, 22));
    final one = _event('Cup', DateTime(2026, 12, 19));
    final merged = mergeEvents([
      ('Mia', [both]),
      ('Leo', [one, both]),
    ]);
    expect([for (final e in merged) e.event.title], ['Cup', 'Party']);
    expect(merged.first.only, ['Leo']);
    expect(merged.last.only, isEmpty);
  });
}
