import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';

TeamRecord rec(
  String course,
  String stroke,
  int distance,
  String gender,
  int? age,
  int place,
  String name,
  int time, {
  String date = '2026-06-01',
}) => TeamRecord.fromRow({
  'course': course,
  'stroke': stroke,
  'distance': distance,
  'gender': gender,
  'age': age,
  'place': place,
  'swimmer_id': 'id-$name',
  'swimmer_name': name,
  'time_cs': time,
  'meet_name': 'Meet',
  'swim_date': date,
  'end_date': null,
});

RelayRecord relay(
  String stroke,
  int distance,
  String gender,
  int place,
  int time, {
  List<String> swimmers = const [],
}) => RelayRecord.fromRow({
  'course': 'lcm',
  'stroke': stroke,
  'distance': distance,
  'leg_distance': distance ~/ 4,
  'gender': gender,
  'place': place,
  'relay_letter': 'A',
  'time_cs': time,
  'meet_name': 'Meet',
  'swim_date': '2026-06-01',
  'end_date': null,
  'swimmers': swimmers,
});

void main() {
  final records = [
    rec('lcm', 'free', 100, 'female', null, 2, 'Cara', 6500),
    rec('lcm', 'free', 100, 'female', null, 1, 'Bea', 6400, date: '2026-07-01'),
    rec('lcm', 'free', 100, 'female', null, 1, 'Ana', 6400),
    rec('lcm', 'free', 50, 'female', null, 1, 'Ana', 3000),
    rec('lcm', 'free', 50, 'female', 12, 1, 'Ana', 3100),
    rec('lcm', 'free', 50, 'female', 10, 1, 'Dee', 3500),
    rec('lcm', 'free', 50, 'male', 14, 1, 'Eli', 2800),
    rec('scm', 'im', 100, 'female', null, 1, 'Ana', 7000),
  ];

  test('ages with records, per gender, youngest first', () {
    expect(recordAges(records, 'female'), [10, 12]);
    expect(recordAges(records, 'male'), [14]);
  });

  test('all-time list grouped by event in the usual order', () {
    final groups = recordsByEvent(records, course: 'lcm', gender: 'female');
    expect(groups.map((g) => g.$1.label), ['50 Free', '100 Free']);
    // Tied first places stay together, earliest swim first.
    expect(groups[1].$2.map((r) => '${r.place} ${r.swimmerName}'), [
      '1 Ana',
      '1 Bea',
      '2 Cara',
    ]);
  });

  test('a single age only shows that age', () {
    final groups = recordsByEvent(
      records,
      course: 'lcm',
      gender: 'female',
      age: 12,
    );
    expect(groups.length, 1);
    expect(groups.single.$2.single.timeCs, 3100);
  });

  test('courses and genders are kept apart', () {
    expect(
      recordsByEvent(records, course: 'scm', gender: 'female').single.$1.label,
      '100 IM',
    );
    expect(recordsByEvent(records, course: 'scm', gender: 'male'), isEmpty);
  });

  test('relays: free before medley, shorter first, with swimmers', () {
    final relays = [
      relay('medley', 200, 'female', 1, 13000),
      relay('free', 400, 'female', 1, 26000),
      relay('free', 200, 'female', 2, 12500),
      relay('free', 200, 'female', 1, 12000, swimmers: ['Ana', 'Bea']),
      relay('free', 200, 'mixed', 1, 11500),
    ];
    final groups = relaysByEvent(relays, course: 'lcm', gender: 'female');
    expect(groups.map((g) => g.$1), [
      '200 Free Relay',
      '400 Free Relay',
      '200 Medley Relay',
    ]);
    expect(groups.first.$2.map((r) => r.place), [1, 2]);
    expect(groups.first.$2.first.swimmers, ['Ana', 'Bea']);
    expect(relaysByEvent(relays, course: 'lcm', gender: 'mixed').length, 1);
  });

  test('new club records: all-time 1st places from the last 30 days', () {
    final today = DateTime(2026, 11, 29);
    final list = [
      rec(
        'lcm',
        'free',
        100,
        'female',
        null,
        1,
        'Ana',
        6400,
        date: '2026-11-20',
      ),
      rec(
        'lcm',
        'free',
        50,
        'female',
        null,
        1,
        'Bea',
        3000,
        date: '2026-11-25',
      ),
      rec('lcm', 'free', 50, 'male', null, 2, 'Cy', 2900, date: '2026-11-25'),
      rec('lcm', 'free', 50, 'male', 12, 1, 'Dan', 3100, date: '2026-11-25'),
      rec('scm', 'back', 50, 'male', null, 1, 'Eli', 3300, date: '2026-10-01'),
    ];
    expect(newTeamRecords(list, today: today).map((r) => r.swimmerName), [
      'Bea',
      'Ana',
    ]);
  });
}
