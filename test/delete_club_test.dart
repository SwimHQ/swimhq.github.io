import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/screens/all_clubs_screen.dart';

void main() {
  group('clubNameMatches', () {
    test('ignores capitals and extra spaces', () {
      expect(
        clubNameMatches(
          '  xavier   school swim CLUB ',
          'Xavier School Swim Club',
        ),
        isTrue,
      );
    });

    test('a different or empty name does not match', () {
      expect(clubNameMatches('Xavier', 'Xavier School Swim Club'), isFalse);
      expect(clubNameMatches('', ''), isFalse);
      expect(clubNameMatches('   ', 'Club'), isFalse);
    });
  });

  test('deleteClubSummary lists what goes, with singular and plural', () {
    final lines = deleteClubSummary({
      'swimmers': 12,
      'groups': 1,
      'coaches': 2,
      'parents': 0,
      'attendance': 340,
      'times': 55,
      'relays': 1,
      'events': 3,
      'invite_codes': 0,
    });
    expect(lines, contains('12 swimmers'));
    expect(lines, contains('1 group'));
    expect(lines, contains('2 coaches and 0 parents taken out of the club'));
    expect(lines, contains('55 times and 1 relay'));
    expect(lines, contains('3 events and meets'));
  });
}
