import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';

void main() {
  test('reads a leaderboard line, with names hidden or not', () {
    final shown = LeaderboardRow.fromRow({
      'place': 1,
      'swimmer_id': 'a',
      'swimmer_name': 'Ana Lee',
      'group_name': 'Gold',
      'on_time': 37,
      'counted': 40,
      'percent': 92.5,
    });
    expect(shown.nameHidden, isFalse);
    expect(attendanceBoardLine(shown), 'On time 37 of 40');
    final half = LeaderboardRow.fromRow({
      'place': 1,
      'on_time': 37.5,
      'counted': 40.5,
    });
    expect(attendanceBoardLine(half), 'On time 37.5 of 40.5');

    final hidden = LeaderboardRow.fromRow({
      'place': 2,
      'swimmer_id': null,
      'swimmer_name': null,
      'group_name': null,
      'points': 4.69,
      'meets': 2,
      'improved_swims': 1,
    });
    expect(hidden.nameHidden, isTrue);
    expect(improvementBoardLine(hidden), '2 meets · 1 faster swim');
  });

  test('formats percents and points', () {
    expect(formatPercent(100), '100%');
    expect(formatPercent(92.5), '92.5%');
    expect(formatPoints(4.69), '4.69 pts');
    expect(formatPoints(1), '1 pt');
    expect(formatPoints(10), '10 pts');
  });

  group('Boys / Girls / Combined', () {
    Map<String, dynamic> att(
      int place,
      String name,
      String g,
      double pct,
      int on,
    ) => {
      'place': place,
      'swimmer_id': name,
      'swimmer_name': name,
      'gender': g,
      'percent': pct,
      'on_time': on,
      'counted': 40,
    };
    final rows = leaderboardRows(
      [
        att(1, 'Ben', 'male', 100, 40),
        att(2, 'Ana', 'female', 95, 38),
        att(2, 'Cy', 'male', 95, 38),
        att(3, 'Dee', 'female', 95, 30),
        att(4, 'Eli', 'male', 90, 36),
        att(4, 'Fay', 'female', 90, 36),
      ],
      namesHidden: false,
      isCoach: true,
    );

    test('combined keeps the database places', () {
      expect(leaderboardFor(rows, BoardGender.combined, improved: false), rows);
    });

    test('girls and boys are placed again, ties share, none skipped', () {
      final girls = leaderboardFor(rows, BoardGender.girls, improved: false);
      expect(
        [for (final r in girls) '${r.swimmerName}:${r.place}'],
        ['Ana:1', 'Dee:2', 'Fay:3'],
      );
      final boys = leaderboardFor(rows, BoardGender.boys, improved: false);
      expect(
        [for (final r in boys) '${r.swimmerName}:${r.place}'],
        ['Ben:1', 'Cy:2', 'Eli:3'],
      );
    });

    test('most improved ties go by points', () {
      final imp = leaderboardRows(
        [
          {'place': 1, 'swimmer_name': 'Ben', 'gender': 'male', 'points': 7.0},
          {
            'place': 2,
            'swimmer_name': 'Ana',
            'gender': 'female',
            'points': 4.0,
          },
          {'place': 2, 'swimmer_name': 'Cy', 'gender': 'male', 'points': 4.0},
          {
            'place': 3,
            'swimmer_name': 'Dee',
            'gender': 'female',
            'points': 4.0 - 1,
          },
        ],
        namesHidden: false,
        isCoach: true,
      );
      final girls = leaderboardFor(imp, BoardGender.girls, improved: true);
      expect(
        [for (final r in girls) '${r.swimmerName}:${r.place}'],
        ['Ana:1', 'Dee:2'],
      );
    });

    test('works with names hidden, and only shows once genders arrive', () {
      final hidden = leaderboardRows(
        [att(1, 'Ben', 'male', 100, 40), att(2, 'Ana', 'female', 95, 38)],
        namesHidden: true,
        isCoach: false,
      );
      final girls = leaderboardFor(hidden, BoardGender.girls, improved: false);
      expect(girls.single.place, 1);
      expect(girls.single.nameHidden, isTrue);
      expect(girls.single.swimmerId, isNull);
      expect(
        leaderboardHasGenders([
          {'place': 1, 'gender': 'male'},
        ]),
        isTrue,
      );
      expect(
        leaderboardHasGenders([
          {'place': 1},
        ]),
        isFalse,
      );
    });
  });
}
