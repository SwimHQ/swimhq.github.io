import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';

void main() {
  test('splits "Name (Club)"', () {
    expect(splitClubName('Bianca Cruz (Xavier School Swim Club)'), (
      'Bianca Cruz',
      'Xavier School Swim Club',
    ));
    expect(splitClubName('Ana (Bea) Cruz (BL Makati)'), (
      'Ana (Bea) Cruz',
      'BL Makati',
    ));
    expect(splitClubName('Ana Cruz'), ('Ana Cruz', ''));
  });

  test('event picker lists events with records, in event order', () {
    TeamRecord r(String stroke, int d, String course) => TeamRecord(
      course: course,
      event: SwimEvent(stroke, d),
      gender: 'female',
      age: null,
      place: 1,
      swimmerId: 'x',
      swimmerName: 'A',
      timeCs: 3000,
      meetName: 'M',
      date: DateTime(2026),
    );
    expect(
      hallOfFameEvents(
        [r('back', 50, 'scm'), r('free', 100, 'lcm'), r('free', 50, 'lcm')],
        const [],
        relays: false,
      ),
      ['50 Free', '100 Free', '50 Back'],
    );
  });

  test('event picker for one course leaves out the other course', () {
    TeamRecord r(String stroke, int d, String course) => TeamRecord(
      course: course,
      event: SwimEvent(stroke, d),
      gender: 'female',
      age: null,
      place: 1,
      swimmerId: 'x',
      swimmerName: 'A',
      timeCs: 3000,
      meetName: 'M',
      date: DateTime(2026),
    );
    final records = [r('free', 50, 'lcm'), r('im', 100, 'scm')];
    expect(hallOfFameEvents(records, const [], relays: false, course: 'lcm'), [
      '50 Free',
    ]);
    expect(hallOfFameEvents(records, const [], relays: false, course: 'scm'), [
      '100 IM',
    ]);
    expect(
      hallOfFameEvents(
        [r('im', 400, 'lcm'), r('im', 200, 'lcm'), r('im', 100, 'scm')],
        const [],
        relays: false,
      ),
      ['100 IM', '200 IM', '400 IM'],
    );
  });
}
