// Monthly dues: the small bits of wording and date maths the dues
// screens share. Kept apart from the screens so they can be tested.

import 'club_basics.dart';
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

/// The days a club can be reminded on, counted from the due day: before
/// (negative), on it (0) and after.
const remindDayChoices = [
  -14, -10, -7, -5, -3, -2, -1, //
  0, 1, 2, 3, 5, 7, 10, 14, 21, 28,
];

/// The most reminders a club can have.
const maxReminders = 10;

/// "3 days before the due day", "On the due day", "1 day after the due day".
String remindDayLabel(int day) {
  if (day == 0) return 'On the due day';
  final n = day.abs();
  return '$n day${n == 1 ? '' : 's'} ${day < 0 ? 'before' : 'after'} the due '
      'day';
}

/// When families are reminded, in one sentence.
String remindersText(List<int> days) {
  if (days.isEmpty) return 'No reminders are sent.';
  String times(List<int> ds, String word) {
    final n = [for (final d in ds) '${d.abs()}'];
    final list = n.length == 1
        ? n.single
        : '${n.sublist(0, n.length - 1).join(', ')} and ${n.last}';
    return '$list day${list == '1' ? '' : 's'} $word';
  }

  final sorted = [...days]..sort();
  final before = [
    for (final d in sorted)
      if (d < 0) d,
  ];
  final after = [
    for (final d in sorted)
      if (d > 0) d,
  ];
  final parts = [
    if (before.isNotEmpty) times(before, 'before the due day'),
    if (days.contains(0)) 'on the due day',
    if (after.isNotEmpty) times(after, 'after the due day'),
  ];
  final last = parts.removeLast();
  return 'Parents who haven\'t paid get a reminder '
      '${parts.isEmpty ? '' : '${parts.join(', ')}, and '}$last.';
}

/// Money the way people write it: "₱3,000" or "₱3,000.50". In the open
/// club's currency, unless [currency] says another.
String formatMoney(num amount, [String? currency]) {
  final symbol = currencySymbol(currency ?? ClubBasics.shown.currency);
  final cents = (amount * 100).round();
  final whole = cents ~/ 100;
  final rest = cents % 100;
  final digits = whole.toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return '$symbol$out${rest == 0 ? '' : '.${rest.toString().padLeft(2, '0')}'}';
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
    this.inactiveSince,
    this.activeOn,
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
    inactiveSince: _date(r['inactive_since']),
    activeOn: _date(r['active_on']),
  );

  final DateTime month;
  final DateTime dueDate;
  final num fee;
  final bool paid;

  /// Who covers this child's dues, if someone else does.
  final String? careOf;

  /// On hold (pays nothing) up to and including this month.
  final DateTime? holdUntil;

  /// Marked inactive from this date (pays nothing this month).
  final DateTime? inactiveSince;

  /// When an inactive child is active again, once the club has set it.
  final DateTime? activeOn;

  /// Pays nothing (free, or care of someone).
  bool get free => fee <= 0;

  bool overdue(DateTime today) =>
      !paid && !free && dateOnly(today).isAfter(dueDate);

  /// "Paid for December", "₱3,000 due Sat 5 Dec",
  /// "₱3,000 overdue (was due Sat 5 Dec)", "Free" or "Care of Xavier".
  String line(DateTime today) {
    if (inactiveSince != null) {
      return activeOn == null
          ? 'Inactive since ${formatDate(inactiveSince!)}'
          : 'Inactive, active again ${formatDate(activeOn!)}';
    }
    if (holdUntil != null) return 'On hold until ${monthLabel(holdUntil!)}';
    if (free) return careOf == null ? 'Free' : 'Care of $careOf';
    if (paid) return 'Paid for ${monthName(month.month)}';
    final due = formatDayShort(dueDate);
    return overdue(today)
        ? '${formatMoney(fee)} overdue (was due $due)'
        : '${formatMoney(fee)} due $due';
  }
}

/// How many swimmers on one fee are settled this month, for the Payment
/// summary card.
class DuesFeeCount {
  const DuesFeeCount(this.name, {required this.paid, required this.swimmers});

  /// "Club fee", the club's own fee name ("Varsity A"), or "Special amount".
  final String name;

  /// Paid, or on a fee that is free this month.
  final int paid;
  final int swimmers;

  bool get complete => paid >= swimmers;

  /// "4/8".
  String get text => '$paid/$swimmers';

  /// For screen readers, which read "4/8" as a date or a fraction.
  String get spoken => '$paid of $swimmers paid';
}

/// Paid counts per fee, from the Dues list's [rows]. Club fee first, then
/// the club's own fees A to Z, then special amounts.
///
/// Swimmers on a fee that isn't charged this month have nothing left to
/// pay, so they count as paid: Varsity A says "8/8" in December too. That
/// means the counts can add up to more than the card's "52 of 80 paid",
/// which leaves them out. Free, care of, on hold and inactive swimmers
/// aren't on a fee, so they aren't counted. Empty when everyone is on the
/// same fee, because the card already says that number.
List<DuesFeeCount> duesByFee(
  Iterable<({String? feeName, num fee, bool paid})> rows,
) {
  const clubFee = 'Club fee';
  const special = 'Special amount';
  // How the database's dues_list names a fee in a month it isn't charged.
  const freeMonth = ' (free this month)';
  final swimmers = <String, int>{};
  final paid = <String, int>{};
  for (final r in rows) {
    var name = r.feeName ?? clubFee;
    final free = r.fee <= 0;
    if (free) {
      if (!name.endsWith(freeMonth)) continue;
      name = name.substring(0, name.length - freeMonth.length);
    }
    swimmers[name] = (swimmers[name] ?? 0) + 1;
    if (r.paid || free) paid[name] = (paid[name] ?? 0) + 1;
  }
  if (swimmers.length < 2) return const [];
  int place(String name) => switch (name) {
    clubFee => 0,
    special => 2,
    _ => 1,
  };
  final names = swimmers.keys.toList()
    ..sort((a, b) {
      final c = place(a).compareTo(place(b));
      return c != 0 ? c : _naturalCompare(a, b);
    });
  return [
    for (final n in names)
      DuesFeeCount(n, paid: paid[n] ?? 0, swimmers: swimmers[n]!),
  ];
}

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);

/// A swimmer's latest break from the club: no dues from one date until the
/// date they are active again.
class DuesBreak {
  DuesBreak({
    required this.id,
    required this.swimmerId,
    required this.from,
    this.activeOn,
    this.feeTypeId,
    this.customFee,
    this.careOf,
  });

  factory DuesBreak.fromRow(Map<String, dynamic> r) => DuesBreak(
    id: r['id'] as String,
    swimmerId: r['swimmer_id'] as String,
    from: DateTime.parse(r['from_date'] as String),
    activeOn: _date(r['active_on']),
    feeTypeId: r['fee_type_id'] as String?,
    customFee: r['custom_fee'] as num?,
    careOf: r['care_of'] as String?,
  );

  final String id;
  final String swimmerId;
  final DateTime from;

  /// The first day they are active again. Null = not set yet.
  final DateTime? activeOn;

  /// The fee they go back to: a named fee, a special amount or care of
  /// someone. All null = the club fee.
  final String? feeTypeId;
  final num? customFee;
  final String? careOf;

  /// Pays nothing for the whole of [month] (its first day).
  bool freeIn(DateTime month) =>
      !from.isAfter(month) &&
      (activeOn == null || !activeOn!.isBefore(addMonths(month, 1)));

  /// Not over yet, or it makes the [month] on screen free: changing their
  /// fee then means changing these dates.
  bool matters(DateTime month, DateTime today) =>
      activeOn == null || activeOn!.isAfter(today) || freeIn(month);
}

/// What a break does to the dues, in words. Dues are per month, and a
/// month they were active in for even one day is charged in full.
String breakEffect(DateTime from, DateTime? activeOn) {
  final first = from.day == 1 ? firstOfMonth(from) : addMonths(from, 1);
  final part = from.day == 1
      ? ''
      : ' ${monthLabel(from)} is still charged, because they were active for '
            'part of it.';
  if (activeOn == null) {
    return 'No dues from ${monthLabel(first)}, until you set the date they '
        'are active again.$part';
  }
  final back = firstOfMonth(activeOn);
  if (!first.isBefore(back)) {
    return 'No month is free: they are active for part of every month.';
  }
  final last = addMonths(back, -1);
  final free = first == last
      ? 'in ${monthLabel(first)}'
      : 'from ${monthLabel(first)} to ${monthLabel(last)}';
  return 'No dues $free. Charged again from ${monthLabel(back)}.$part';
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

/// Reads a typed amount ("3,000", "₱ 2000.50", "RM45"). Null when it
/// isn't a number, or is below zero.
num? parseMoney(String text) {
  final n = num.tryParse(text.replaceAll(RegExp(r'^\s*[^\d.\-]*|[,\s]'), ''));
  return n == null || n < 0 ? null : n;
}

/// True when every word of [query] is in [name] (any order, any case),
/// so "joy villa" finds "Villaruel, Patricia Joy". Empty query = all.
bool matchesSearch(String name, String query) {
  final hay = name.toLowerCase().replaceAll(',', ' ');
  final words = query.toLowerCase().replaceAll(',', ' ').split(RegExp(r'\s+'));
  return words.where((w) => w.isNotEmpty).every(hay.contains);
}
