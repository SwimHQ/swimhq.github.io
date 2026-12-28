// Monthly dues: the small bits of wording and date maths the dues
// screens share. Kept apart from the screens so they can be tested.

import 'logic.dart';

/// The months a fee charges in, in words: [4, 5, 6] -> "April to June",
/// [1, 4, 5, 6] -> "January and April to June". Null or all 12 -> null
/// (every month).
String? chargeMonthsText(List<int>? months) {
  if (months == null) return null;
  final m = months.where((x) => x >= 1 && x <= 12).toSet().toList()..sort();
  if (m.isEmpty || m.length == 12) return null;
  final parts = <String>[];
  var start = m.first;
  var prev = m.first;
  void close() {
    final a = monthName(start);
    final b = monthName(prev);
    parts.add(
      start == prev
          ? a
          : prev == start + 1
          ? '$a, $b'
          : '$a to $b',
    );
  }

  for (final x in m.skip(1)) {
    if (x != prev + 1) {
      close();
      start = x;
    }
    prev = x;
  }
  close();
  if (parts.length == 1) return parts.single;
  return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
}

/// The first day of [d]'s month.
DateTime firstOfMonth(DateTime d) => DateTime(d.year, d.month);

/// The first day of the month [by] months after [month] (before, if
/// negative).
DateTime addMonths(DateTime month, int by) =>
    DateTime(month.year, month.month + by);

/// The due date in [month]. A due day past the end of a short month
/// means its last day (the 31st in February is the 28th or 29th).
DateTime dueDateIn(DateTime month, int dueDay) {
  final lastDay = DateTime(month.year, month.month + 1, 0).day;
  return DateTime(month.year, month.month, dueDay.clamp(1, lastDay));
}

/// Pesos the way people write them: "₱3,000" or "₱3,000.50".
String formatPeso(num amount) {
  final cents = (amount * 100).round();
  final whole = cents ~/ 100;
  final rest = cents % 100;
  final digits = whole.toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return '₱$out${rest == 0 ? '' : '.${rest.toString().padLeft(2, '0')}'}';
}

/// "1st", "2nd", "3rd", "5th", "21st"...
String ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// One child's dues this month, as the parent sees it.
class ChildDues {
  ChildDues({
    required this.month,
    required this.dueDate,
    required this.fee,
    required this.paid,
    this.careOf,
    this.holdUntil,
  });

  factory ChildDues.fromRow(Map<String, dynamic> r) => ChildDues(
    month: DateTime.parse(r['month'] as String),
    dueDate: DateTime.parse(r['due_date'] as String),
    fee: (r['monthly_fee'] as num?) ?? 0,
    paid: r['paid'] == true,
    careOf: r['care_of'] as String?,
    holdUntil: r['hold_until'] == null
        ? null
        : DateTime.parse(r['hold_until'] as String),
  );

  final DateTime month;
  final DateTime dueDate;
  final num fee;
  final bool paid;

  /// Who covers this child's dues, if someone else does.
  final String? careOf;

  /// On hold (pays nothing) up to and including this month.
  final DateTime? holdUntil;

  /// Pays nothing (free, or care of someone).
  bool get free => fee <= 0;

  bool overdue(DateTime today) =>
      !paid && !free && dateOnly(today).isAfter(dueDate);

  /// "Paid for December", "₱3,000 due Sat 5 Dec",
  /// "₱3,000 overdue (was due Sat 5 Dec)", "Free" or "Care of Xavier".
  String line(DateTime today) {
    if (holdUntil != null) return 'On hold until ${monthLabel(holdUntil!)}';
    if (free) return careOf == null ? 'Free' : 'Care of $careOf';
    if (paid) return 'Paid for ${monthName(month.month)}';
    final due = formatDayShort(dueDate);
    return overdue(today)
        ? '${formatPeso(fee)} overdue (was due $due)'
        : '${formatPeso(fee)} due $due';
  }
}

/// How many swimmers on one fee have paid this month, for the Payment
/// summary card.
class DuesFeeCount {
  const DuesFeeCount(this.name, {this.paid = 0, this.owing = 0, this.note});

  /// "Club fee", the club's own fee name ("Varsity A"), or "Special amount".
  final String name;
  final int paid;

  /// Swimmers who pay something on this fee this month.
  final int owing;

  /// Said instead of the numbers when nobody pays: "Free in December".
  final String? note;

  /// "4/8", or the note.
  String get text => note ?? '$paid/$owing';

  /// For screen readers, which read "4/8" as a date or a fraction.
  String get spoken => note ?? '$paid of $owing paid';
}

/// Paid counts per fee in [month], from the Dues list's [rows] and the
/// club's other fees ([types]). Club fee first, then the club's own fees A
/// to Z, then special amounts.
///
/// Only swimmers who pay something are counted, so the numbers add up to
/// the card's "52 of 80 paid". A fee with swimmers on it but nobody paying
/// this month still shows, with the reason. Empty when everyone is on the
/// same fee, because the card already says that number.
List<DuesFeeCount> duesByFee(
  Iterable<({String? feeName, num fee, bool paid})> rows,
  Iterable<({String name, int swimmers, List<int>? months})> types,
  DateTime month,
) {
  const clubFee = 'Club fee';
  const special = 'Special amount';
  final owing = <String, int>{};
  final paid = <String, int>{};
  for (final r in rows) {
    if (r.fee <= 0) continue;
    final name = r.feeName ?? clubFee;
    owing[name] = (owing[name] ?? 0) + 1;
    if (r.paid) paid[name] = (paid[name] ?? 0) + 1;
  }
  final notes = {
    for (final t in types)
      if (t.swimmers > 0 && !owing.containsKey(t.name))
        t.name: t.months != null && !t.months!.contains(month.month)
            ? 'Free in ${monthName(month.month)}'
            : 'No one to pay',
  };
  int place(String name) => switch (name) {
    clubFee => 0,
    special => 2,
    _ => 1,
  };
  final names = [...owing.keys, ...notes.keys]
    ..sort((a, b) {
      final c = place(a).compareTo(place(b));
      return c != 0 ? c : _naturalCompare(a, b);
    });
  if (names.length < 2) return const [];
  return [
    for (final n in names)
      DuesFeeCount(n, paid: paid[n] ?? 0, owing: owing[n] ?? 0, note: notes[n]),
  ];
}

/// The "All groups" choice on the Dues list.
const allGroups = 'All groups';

/// The choice for swimmers who aren't in a group.
const noGroup = 'No group';

/// The group choices on the Dues list, A to Z (natural order, so
/// "Group 2" comes before "Group 10"), with "No group" last if needed.
List<String> duesGroupNames(Iterable<String?> groups) {
  final names = {for (final g in groups) ?g}.toList()..sort(_naturalCompare);
  if (groups.any((g) => g == null)) names.add(noGroup);
  return names;
}

int _naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final pa = re.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final pb = re.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final na = int.tryParse(pa[i]);
    final nb = int.tryParse(pb[i]);
    final c = na != null && nb != null
        ? na.compareTo(nb)
        : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

/// Reads an amount typed in pesos ("3,000", "₱ 2000.50"). Null when it
/// isn't a number, or is below zero.
num? parsePesos(String text) {
  final n = num.tryParse(text.replaceAll(RegExp(r'[,\s₱]'), ''));
  return n == null || n < 0 ? null : n;
}

/// True when every word of [query] is in [name] (any order, any case),
/// so "joy villa" finds "Villaruel, Patricia Joy". Empty query = all.
bool matchesSearch(String name, String query) {
  final hay = name.toLowerCase().replaceAll(',', ' ');
  final words = query.toLowerCase().replaceAll(',', ' ').split(RegExp(r'\s+'));
  return words.where((w) => w.isNotEmpty).every(hay.contains);
}
