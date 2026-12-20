import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/roster.dart';

Swimmer swimmer(
  String first,
  String last,
  String? group, {
  bool active = true,
}) => Swimmer(
  id: '$first$last',
  firstName: first,
  lastName: last,
  birthDate: DateTime(2012, 6, 1),
  gender: 'female',
  currentGroupId: group,
  active: active,
);

void main() {
  final seniors = Group(id: 's', name: 'Seniors', level: 6);
  final juniors = Group(id: 'j', name: 'Juniors 1', level: 4);
  final old = Group(id: 'o', name: 'Old group', level: 2, archived: true);
  final empty = Group(id: 'e', name: 'Empty', level: 3);

  test('Roster lists swimmers by group, highest level first, A-Z', () {
    final roster = buildRoster(
      [juniors, seniors, old, empty],
      [
        swimmer('Ana', 'Ruiz', 'j'),
        swimmer('Ben', 'Cruz', 's'),
        swimmer('Cara', 'Abad', 'j'),
        swimmer('Dan', 'Lee', 'j', active: false), // left the club
        swimmer('Eve', 'Tan', null),
        swimmer('Fe', 'Go', 'o'), // archived group
      ],
    );
    expect(
      [for (final g in roster) rosterGroupName(g.$1)],
      ['Seniors', 'Juniors 1', 'No group'],
    );
    expect([for (final s in roster[1].$2) s.lastName], ['Abad', 'Ruiz']);
    expect([for (final s in roster[2].$2) s.lastName], ['Go', 'Tan']);
  });

  test('Roster PDF page has every group and swimmer', () {
    final roster = buildRoster([seniors], [swimmer('Ben', 'Cruz', 's')]);
    final html = rosterHtml('Xavier <Club>', roster, DateTime(2026, 12, 11));
    expect(html, contains('Xavier &lt;Club&gt; - Current roster'));
    expect(html, contains('1 swimmer<'));
    expect(html, contains('Seniors (1)'));
    expect(html, contains('Cruz, Ben'));
    expect(html, contains('<td>14</td>'));
  });

  test('Swimmers who left are listed A-Z with the day they left', () {
    final dan = Swimmer(
      id: 'd',
      firstName: 'Dan',
      lastName: 'Lee',
      birthDate: DateTime(2012, 6, 1),
      gender: 'male',
      active: false,
      leftOn: DateTime(2026, 11, 3),
    );
    final left = leftSwimmers([
      swimmer('Ana', 'Ruiz', 'j'),
      dan,
      swimmer('Cara', 'Abad', null, active: false),
    ]);
    expect([for (final s in left) s.lastName], ['Abad', 'Lee']);
    expect(
      leftDetails(dan, DateTime(2026, 12, 20)),
      'Left 3 Nov 2026  ·  Age 14  ·  Male',
    );
    expect(
      leftDetails(left.first, DateTime(2026, 12, 20)),
      'Age 14  ·  Female',
    );
  });
}
