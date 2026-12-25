/// The club's current roster: every active swimmer, by training group.
/// Pure logic (no screens), so it can be tested; the screen is
/// lib/screens/roster_screen.dart.
library;

import 'dart:convert';

import 'logic.dart';
import 'models.dart';

/// One group on the roster with its swimmers (A–Z by last name).
/// [group] is null for swimmers not in any group yet.
typedef RosterGroup = (Group? group, List<Swimmer> swimmers);

/// Active swimmers sorted into their groups, in group order (highest level
/// first, like the Training Groups tab). Groups with nobody in them are
/// left out. Swimmers without a group come last, under "No group".
List<RosterGroup> buildRoster(List<Group> groups, List<Swimmer> swimmers) {
  final active = [
    for (final s in swimmers)
      if (s.active) s,
  ]..sort(compareSwimmers);
  // Archived groups are left out, so their swimmers show under No group.
  final shown = sortGroups(groups);
  final ids = {for (final g in shown) g.id};
  final result = <RosterGroup>[];
  for (final g in shown) {
    final inGroup = [
      for (final s in active)
        if (s.currentGroupId == g.id) s,
    ];
    if (inGroup.isNotEmpty) result.add((g, inGroup));
  }
  final none = [
    for (final s in active)
      if (s.currentGroupId == null || !ids.contains(s.currentGroupId)) s,
  ];
  if (none.isNotEmpty) result.add((null, none));
  return result;
}

/// Swimmers who have left the club, A–Z by last name, for the roster's
/// "Left the club" section.
List<Swimmer> leftSwimmers(List<Swimmer> swimmers) => [
  for (final s in swimmers)
    if (!s.active) s,
]..sort(compareSwimmers);

/// "Left 3 Nov 2026  ·  Age 14  ·  Male", under a swimmer who left.
String leftDetails(Swimmer s, [DateTime? today]) => [
  if (s.leftOn != null) 'Left ${formatDate(s.leftOn!)}',
  rosterDetails(s, today),
].join('  ·  ');

/// The name a roster group shows.
String rosterGroupName(Group? g) => g?.name ?? 'No group';

/// "Age 14  ·  Male", next to a swimmer on the roster.
String rosterDetails(Swimmer s, [DateTime? today]) =>
    'Age ${ageOn(s.birthDate, today)}  ·  '
    '${s.gender == 'male' ? 'Male' : 'Female'}';

/// The roster as a printable page (Save as PDF): one table per group.
String rosterHtml(
  String clubName,
  List<RosterGroup> roster, [
  DateTime? today,
]) {
  final day = today ?? DateTime.now();
  final total = roster.fold(0, (n, g) => n + g.$2.length);
  final b = StringBuffer()
    ..write('<!DOCTYPE html><html><head><meta charset="utf-8">')
    ..write('<title>${htmlEscape.convert('$clubName - Roster')}</title>')
    ..write('<style>body{font-family:Arial,sans-serif;font-size:12px;}')
    ..write('h1{font-size:18px;margin:0}h2{font-size:14px;margin:16px 0 4px}')
    ..write('table{border-collapse:collapse;width:100%}')
    ..write('td,th{border:1px solid #bbb;padding:3px 6px;text-align:left}')
    ..write('th{background:#eef}.n{width:28px;text-align:right}')
    ..write('h2,table{break-inside:avoid}</style></head><body>')
    ..write('<h1>${htmlEscape.convert(clubName)} - Current roster</h1>')
    ..write(
      '<div>${formatDate(day)}  ·  $total ${total == 1 ? 'swimmer' : 'swimmers'}</div>',
    );
  for (final (g, list) in roster) {
    b
      ..write('<h2>${htmlEscape.convert(rosterGroupName(g))} ')
      ..write('(${list.length})</h2><table><tr><th class="n">#</th>')
      ..write('<th>Name</th><th>Age</th><th>Gender</th><th>Birthday</th></tr>');
    for (var i = 0; i < list.length; i++) {
      final s = list[i];
      b.write(
        '<tr><td class="n">${i + 1}</td>'
        '<td>${htmlEscape.convert(s.realListName)}</td>'
        '<td>${ageOn(s.birthDate, day)}</td>'
        '<td>${s.gender == 'male' ? 'Male' : 'Female'}</td>'
        '<td>${formatDate(s.birthDate)}</td></tr>',
      );
    }
    b.write('</table>');
  }
  return (b..write('</body></html>')).toString();
}
