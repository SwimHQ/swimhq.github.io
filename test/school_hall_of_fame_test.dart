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
}
