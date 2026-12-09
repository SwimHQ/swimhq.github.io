import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/models.dart';

void main() {
  final rows = [
    {
      'place': 1,
      'swimmer_id': 'a',
      'swimmer_name': 'Ana Cruz',
      'group_name': 'Gold',
      'percent': 98.5,
    },
  ];

  test('parents and swimmers get no names while hidden', () {
    final r = leaderboardRows(rows, namesHidden: true, isCoach: false).single;
    expect(r.nameHidden, isTrue);
    expect(r.swimmerId, isNull);
    expect(r.groupName, isNull);
    expect(r.place, 1);
    expect(r.percent, 98.5);
  });

  test('coaches keep the names while hidden', () {
    final r = leaderboardRows(rows, namesHidden: true, isCoach: true).single;
    expect(r.swimmerName, 'Ana Cruz');
  });

  test('everyone sees names when not hidden', () {
    final r = leaderboardRows(rows, namesHidden: false, isCoach: false).single;
    expect(r.swimmerName, 'Ana Cruz');
  });
}
