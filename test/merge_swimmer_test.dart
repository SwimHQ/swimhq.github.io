import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/merge_swimmer_dialog.dart';

Swimmer _s(String id, String first, String last, DateTime born) => Swimmer(
  id: id,
  firstName: first,
  lastName: last,
  birthDate: born,
  gender: 'female',
);

void main() {
  final keep = _s('k', 'Leah', 'Cruz', DateTime(2012, 4, 5));

  test('likely matches come first, the kept swimmer is left out', () {
    final list = mergeChoices(keep, [
      _s('a', 'Ana', 'Abad', DateTime(2010, 1, 1)),
      _s('b', 'Lea', 'Cruz', DateTime(2012, 4, 5)),
      _s('c', 'Mia', 'Bautista', DateTime(2012, 4, 5)),
      keep,
    ]);
    expect([for (final s in list) s.id], ['c', 'b', 'a']);
  });

  test('same first name counts as a likely match', () {
    expect(
      looksLikeSameSwimmer(keep, _s('x', 'leah ', 'Kruz', DateTime(2011))),
      isTrue,
    );
    expect(
      looksLikeSameSwimmer(keep, _s('y', 'Ana', 'Abad', DateTime(2011))),
      isFalse,
    );
  });
}
