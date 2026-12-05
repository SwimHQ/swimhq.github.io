import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/screens/school_coaches_screen.dart';

SchoolCoach _c(String name, {bool head = false}) => SchoolCoach(
  memberId: name,
  userId: name,
  clubId: 'club',
  isHead: head,
  name: name,
  email: '',
);

void main() {
  test('head coach first, then A to Z', () {
    final sorted = sortCoaches([_c('zed'), _c('Bea'), _c('Mia', head: true)]);
    expect(sorted.map((c) => c.name), ['Mia', 'Bea', 'zed']);
  });

  test('role label', () {
    expect(_c('Mia', head: true).roleLabel, 'Head coach');
    expect(_c('Bea').roleLabel, 'Assistant coach');
    final sec = SchoolCoach(
      memberId: 'r',
      userId: 'r',
      clubId: 'club',
      isHead: false,
      name: 'Riofil',
      email: '',
      shownAsSecretary: true,
    );
    expect(sec.roleLabel, 'Secretary');
  });
}
