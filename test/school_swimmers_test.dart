import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/screens/school_swimmers_screen.dart';

SchoolSwimmer s(String first, String last) =>
    SchoolSwimmer(id: first, clubId: 'c', firstName: first, lastName: last);

void main() {
  test('filters by name and sorts by last name', () {
    final all = [s('Ana', 'Santos'), s('Ben', 'Cruz'), s('Cara', 'Bautista')];
    expect(filterSchoolSwimmers(all, '').map((x) => x.id), [
      'Cara',
      'Ben',
      'Ana',
    ]);
    expect(filterSchoolSwimmers(all, 'A SA').map((x) => x.id), ['Ana']);
    expect(filterSchoolSwimmers(all, 'zzz'), isEmpty);
  });
}
