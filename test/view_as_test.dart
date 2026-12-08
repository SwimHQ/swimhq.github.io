import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/view_as_screen.dart';
import 'package:swimbase/widgets/common.dart';

Swimmer swimmer(String id, String first, String last) => Swimmer(
  id: id,
  firstName: first,
  lastName: last,
  birthDate: DateTime(2014, 5, 1),
  gender: 'female',
);

void main() {
  test('groupParents puts each parent with their children A to Z', () {
    final swimmers = [
      swimmer('a', 'Ana', 'Cruz'),
      swimmer('b', 'Ben', 'Abad'),
      swimmer('c', 'Cy', 'Reyes'),
    ];
    final parents = groupParents(
      links: [
        {'swimmer_id': 'a', 'parent_user_id': 'p1'},
        {'swimmer_id': 'b', 'parent_user_id': 'p1'},
        {'swimmer_id': 'c', 'parent_user_id': 'p2'},
        {'swimmer_id': 'gone', 'parent_user_id': 'p3'},
      ],
      parentNames: {'p1': 'Zed Cruz', 'p2': ''},
      swimmers: swimmers,
    );
    expect(parents.map((p) => p.name), ['Parent of Cy Reyes', 'Zed Cruz']);
    expect(parents.last.children.map((c) => c.firstName), ['Ben', 'Ana']);
  });

  test('PreviewMode is on only between enter and leave', () {
    expect(PreviewMode.active, isFalse);
    PreviewMode.enter();
    expect(PreviewMode.active, isTrue);
    PreviewMode.leave();
    expect(PreviewMode.active, isFalse);
    PreviewMode.leave();
    expect(PreviewMode.active, isFalse);
  });
}
