import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/dues.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/widgets/dues_summary_card.dart';

void main() {
  test('search matches every word, any order', () {
    const n = 'Villaruel, Patricia Joy';
    expect(matchesSearch(n, ''), isTrue);
    expect(matchesSearch(n, 'villa'), isTrue);
    expect(matchesSearch(n, 'joy villa'), isTrue);
    expect(matchesSearch(n, 'Villaruel, Pat'), isTrue);
    expect(matchesSearch(n, 'ulrika'), isFalse);
  });

  test('months a fee charges in, in words', () {
    expect(chargeMonthsText(null), isNull);
    expect(chargeMonthsText([]), isNull);
    expect(chargeMonthsText(List.generate(12, (i) => i + 1)), isNull);
    expect(chargeMonthsText([6, 4, 5]), 'April to June');
    expect(chargeMonthsText([4]), 'April');
    expect(chargeMonthsText([4, 5]), 'April, May');
    expect(chargeMonthsText([1, 4, 5, 6]), 'January and April to June');
    expect(
      chargeMonthsText([1, 3, 4, 5, 9]),
      'January, March to May and September',
    );
  });

  test('pesos are written with commas, and cents only when needed', () {
    expect(formatMoney(3000), '₱3,000');
    expect(formatMoney(500), '₱500');
    expect(formatMoney(1234567.5), '₱1,234,567.50');
    expect(formatMoney(0.05), '₱0.05');
  });

  test('a due day past the end of a short month is its last day', () {
    expect(dueDateIn(DateTime(2027, 2), 31), DateTime(2027, 2, 28));
    expect(dueDateIn(DateTime(2028, 2), 30), DateTime(2028, 2, 29));
    expect(dueDateIn(DateTime(2026, 12), 5), DateTime(2026, 12, 5));
  });

  test('ordinals', () {
    expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 31].map(ordinal).toList(), [
      '1st',
      '2nd',
      '3rd',
      '4th',
      '11th',
      '12th',
      '13th',
      '21st',
      '22nd',
      '31st',
    ]);
  });

  test('months move across the year end', () {
    expect(addMonths(DateTime(2026, 12), 1), DateTime(2027, 1));
    expect(addMonths(DateTime(2027, 1), -1), DateTime(2026, 12));
    expect(monthLabel(DateTime(2026, 12)), 'December 2026');
  });

  group('the line on a parent\'s child card', () {
    ChildDues dues({required bool paid}) => ChildDues.fromRow({
      'month': '2026-12-01',
      'due_date': '2026-12-05',
      'monthly_fee': 3000,
      'paid': paid,
    });

    test('paid', () {
      expect(dues(paid: true).line(DateTime(2026, 12, 9)), 'Paid for December');
      expect(dues(paid: true).overdue(DateTime(2026, 12, 9)), isFalse);
    });

    test('due soon, with the amount', () {
      final d = dues(paid: false);
      expect(d.line(DateTime(2026, 12, 4)), '₱3,000 due Sat 5 Dec');
      expect(d.line(DateTime(2026, 12, 5, 18)), '₱3,000 due Sat 5 Dec');
      expect(d.overdue(DateTime(2026, 12, 5, 18)), isFalse);
    });

    test('overdue', () {
      final d = dues(paid: false);
      expect(d.overdue(DateTime(2026, 12, 6)), isTrue);
      expect(
        d.line(DateTime(2026, 12, 6)),
        '₱3,000 overdue (was due Sat 5 Dec)',
      );
    });
  });

  test('group choices sort naturally, with No group last', () {
    expect(
      duesGroupNames([
        'Juniors 2',
        'Developmental Group 10',
        null,
        'Developmental Group 2',
        'Juniors 2',
      ]),
      ['Developmental Group 2', 'Developmental Group 10', 'Juniors 2', noGroup],
    );
  });

  test('typed amounts', () {
    expect(parseMoney('3,000'), 3000);
    expect(parseMoney('₱ 2000.50'), 2000.5);
    expect(parseMoney('0'), 0);
    expect(parseMoney('-5'), isNull);
    expect(parseMoney('abc'), isNull);
  });

  test('free and care-of children', () {
    ChildDues dues(String? careOf) => ChildDues.fromRow({
      'month': '2026-12-01',
      'due_date': '2026-12-05',
      'monthly_fee': 0,
      'paid': false,
      'care_of': careOf,
    });
    expect(dues(null).line(DateTime(2026, 12, 9)), 'Free');
    expect(
      dues('Xavier School').line(DateTime(2026, 12, 9)),
      'Care of Xavier School',
    );
    expect(dues(null).overdue(DateTime(2026, 12, 9)), isFalse);
  });

  test('payment summary numbers', () {
    final d = DuesSummary.fromRow({
      'month': '2026-12-01',
      'due_date': '2026-12-05',
      'started': true,
      'owing': 105,
      'paid': 42,
      'free': 3,
      'expected': null,
      'collected': null,
    });
    expect(d.unpaid, 63);
    expect(d.percent, 40);
    expect(d.expected, isNull);
  });

  group('paid count per fee', () {
    ({String? feeName, num fee, bool paid}) row(
      String? name,
      num fee, {
      bool paid = false,
    }) => (feeName: name, fee: fee, paid: paid);
    List<String> say(List<DuesFeeCount> fees) => [
      for (final f in fees) '${f.name} ${f.text}',
    ];

    test('club fee first, and only swimmers who are on a fee', () {
      final fees = duesByFee([
        row('Varsity B', 2000, paid: true),
        row('Varsity B', 2000),
        row('Special amount', 500, paid: true),
        row(null, 4000, paid: true),
        row('Non-Xavier', 4500),
        // Not on a fee, so they aren't in any count.
        row('Free', 0),
        row('Care of Xavier', 0),
        row('On hold until March 2027', 0, paid: true),
        row('Inactive since 15 Jan 2027', 0),
        row('Left the club', 0, paid: true),
      ]);
      expect(say(fees), [
        'Club fee 1/1',
        'Non-Xavier 0/1',
        'Varsity B 1/2',
        'Special amount 1/1',
      ]);
      expect([for (final f in fees) f.complete], [true, false, false, true]);
      expect(fees.last.spoken, '1 of 1 paid');
    });

    test('a fee that is free this month counts as complete', () {
      final fees = duesByFee([
        row(null, 4000),
        row('Varsity A (free this month)', 0),
        row('Varsity A (free this month)', 0),
      ]);
      expect(say(fees), ['Club fee 0/1', 'Varsity A 2/2']);
      expect(fees.last.complete, isTrue);
    });

    test('nothing extra when everyone is on one fee', () {
      expect(duesByFee([row(null, 4000), row('Free', 0)]), isEmpty);
    });
  });

  test('on hold', () {
    final d = ChildDues.fromRow({
      'month': '2027-01-01',
      'due_date': '2027-01-05',
      'monthly_fee': 0,
      'paid': false,
      'hold_until': '2027-03-01',
    });
    expect(d.line(DateTime(2027, 1, 9)), 'On hold until March 2027');
    expect(d.overdue(DateTime(2027, 1, 9)), isFalse);
  });
}
