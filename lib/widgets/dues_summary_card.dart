import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../dues.dart';
import '../logic.dart';
import '../models.dart';
import '../screens/dues_screen.dart';
import 'brand_parts.dart';
import 'common.dart';
import 'dashboard_cards.dart' show SideBySide;

/// This month's dues in numbers, from the database's dues_summary.
class DuesSummary {
  DuesSummary({
    required this.month,
    required this.dueDate,
    required this.started,
    required this.owing,
    required this.paid,
    required this.free,
    this.expected,
    this.collected,
  });

  factory DuesSummary.fromRow(Map<String, dynamic> r) => DuesSummary(
    month: DateTime.parse(r['month'] as String),
    dueDate: DateTime.parse(r['due_date'] as String),
    started: r['started'] == true,
    owing: (r['owing'] as num?)?.toInt() ?? 0,
    paid: (r['paid'] as num?)?.toInt() ?? 0,
    free: (r['free'] as num?)?.toInt() ?? 0,
    expected: r['expected'] as num?,
    collected: r['collected'] as num?,
  );

  final DateTime month;
  final DateTime dueDate;

  /// False before the month dues start.
  final bool started;

  /// Swimmers who pay something this month.
  final int owing;
  final int paid;

  /// Free or "care of": they pay nothing.
  final int free;

  /// Pesos: only for the head coach and secretaries (null for others).
  final num? expected;
  final num? collected;

  int get unpaid => owing - paid;

  /// 0 to 100, or null when nobody pays.
  int? get percent => owing == 0 ? null : (paid * 100 / owing).round();
}

/// "Payment summary" on the Team Dashboard: how many families have paid
/// this month, shown next to [besides] (the attendance summary) on wide
/// screens and under it on phones. When the club doesn't track dues (or
/// the dues SQL update hasn't been run, or this coach isn't the head coach
/// or a secretary) only [besides] shows, full width.
class DuesSummaryCard extends StatefulWidget {
  const DuesSummaryCard({
    super.key,
    required this.club,
    required this.besides,
    this.over,
    this.under,
    this.refreshCount = 0,
  });
  final Membership club;
  final Widget besides;

  /// Shown above or under both cards, full width. The Team Dashboard puts
  /// today's training in one of them.
  final Widget? over;
  final Widget? under;
  final int refreshCount;

  @override
  State<DuesSummaryCard> createState() => _DuesSummaryCardState();
}

class _DuesSummaryCardState extends State<DuesSummaryCard> {
  late Future<(DuesSummary, List<DuesFeeCount>)?> _data = _load();

  Future<(DuesSummary, List<DuesFeeCount>)?> _load() async {
    final summary = await _loadSummary();
    if (summary == null) return null;
    // Other coaches don't see the card, and may not read the Dues list.
    final fees = summary.started && summary.expected != null
        ? await _loadFees(summary.month)
        : const <DuesFeeCount>[];
    return (summary, fees);
  }

  /// Who has paid, per fee. Empty when it can't be read, so the rest of the
  /// card still shows.
  Future<List<DuesFeeCount>> _loadFees(DateTime month) async {
    try {
      final (rows, types) = await (
        rpcAllRows(
          'dues_list',
          params: {'p_club_id': widget.club.clubId, 'p_month': dbDate(month)},
        ),
        rpcAllRows(
          'dues_fee_types_get',
          params: {'p_club_id': widget.club.clubId},
        ),
      ).wait;
      return duesByFee(
        [
          for (final r in rows)
            (
              feeName: r['fee_name'] as String?,
              fee: (r['monthly_fee'] as num?) ?? 0,
              paid: r['paid'] == true,
            ),
        ],
        [
          for (final t in types.map(FeeType.fromRow))
            (name: t.name, swimmers: t.swimmers, months: t.months),
        ],
        month,
      );
    } catch (_) {
      return const [];
    }
  }

  Future<DuesSummary?> _loadSummary() async {
    try {
      final rows = await db.rpc(
        'dues_summary',
        params: {
          'p_club_id': widget.club.clubId,
          'p_month': dbDate(firstOfMonth(DateTime.now())),
        },
      );
      final list = rows as List;
      return list.isEmpty
          ? null
          : DuesSummary.fromRow(Map<String, dynamic>.from(list.first));
    } catch (_) {
      return null;
    }
  }

  @override
  void didUpdateWidget(DuesSummaryCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _data = _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(DuesSummary, List<DuesFeeCount>)?>(
      future: _data,
      builder: (context, snapshot) {
        final d = snapshot.data?.$1;
        final fees = snapshot.data?.$2 ?? const <DuesFeeCount>[];
        // Only the head coach, secretaries and school admins get the
        // amounts back; other coaches don't see the card at all.
        final cards = d == null || d.expected == null
            ? widget.besides
            : SideBySide(
                padding: EdgeInsets.zero,
                gap: 16,
                sameHeight: true,
                left: widget.besides,
                right: _card(context, d, fees),
              );
        final over = widget.over;
        final under = widget.under;
        if (over == null && under == null) return cards;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (over != null) ...[over, const SizedBox(height: 16)],
            cards,
            if (under != null) ...[const SizedBox(height: 16), under],
          ],
        );
      },
    );
  }

  Widget _card(BuildContext context, DuesSummary d, List<DuesFeeCount> fees) {
    final text = Theme.of(context).textTheme;
    final quiet = quietText(context);
    // Head coach and secretaries can open the Dues list from here.
    void open() => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => DuesScreen(club: widget.club)));
    Widget line(
      String label,
      String value, {
      TextStyle? style,
      String? spoken,
    }) => Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: Text(label, style: quiet)),
        const SizedBox(width: 8),
        Text(value, style: style ?? text.titleSmall, semanticsLabel: spoken),
      ],
    );
    Widget bar(num part, num whole) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ExcludeSemantics(
        child: LinearProgressIndicator(
          value: whole == 0 ? 0 : (part / whole).clamp(0, 1).toDouble(),
          minHeight: 10,
          borderRadius: BorderRadius.circular(5),
          backgroundColor: BrandPalette.of(context).border,
        ),
      ),
    );
    final collected = d.collected ?? 0;
    final expected = d.expected ?? 0;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            // Beside a taller attendance card, the parts spread out to fill
            // this one instead of leaving a gap at the bottom.
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),
                  Semantics(
                    container: true,
                    header: true,
                    child: Text('Payment summary', style: text.titleMedium),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${monthLabel(d.month)}, due ${formatDayShort(d.dueDate)}',
                    style: quiet,
                  ),
                  if (!d.started)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text('Dues haven\'t started yet this month.'),
                    ),
                ],
              ),
              if (d.started) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                text: '${d.paid}',
                                style: text.displayMedium?.copyWith(
                                  height: 1.1,
                                ),
                                children: [
                                  TextSpan(
                                    text: ' of ${d.owing} paid',
                                    style: text.titleLarge,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (d.percent != null)
                            Text('${d.percent}%', style: text.titleSmall),
                        ],
                      ),
                      bar(d.paid, d.owing),
                      if (d.free > 0)
                        line('Free, care of or on hold', '${d.free}'),
                    ],
                  ),
                ),
                _unpaid(context, d),
                if (fees.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Paid by fee', style: text.titleSmall),
                        for (final f in fees)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: line(
                              f.name,
                              f.text,
                              spoken: f.spoken,
                              style: f.note == null ? null : quiet,
                            ),
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(
                    children: [
                      line(
                        'Collected',
                        formatPeso(collected),
                        style: text.titleLarge,
                      ),
                      bar(collected, expected),
                      line('Expected this month', formatPeso(expected)),
                    ],
                  ),
                ),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: CardLink(label: 'Open the dues list', onPressed: open),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// How many still have to pay, in red once the due date has passed.
  Widget _unpaid(BuildContext context, DuesSummary d) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    // Counted in hours and rounded, for days when the clock changes.
    final late = (dateOnly().difference(d.dueDate).inHours / 24).round();
    String days(int n) => '$n ${n == 1 ? 'day' : 'days'}';
    final (icon, title, hint, colour, wash) = d.unpaid <= 0
        ? (Icons.check_circle, 'Everyone has paid', null, c.success, c.panel)
        : late > 0
        ? (
            Icons.schedule,
            '${d.unpaid} not paid',
            '${days(late)} overdue',
            c.dangerText,
            c.dangerTint,
          )
        : (
            Icons.schedule,
            '${d.unpaid} not paid yet',
            late == 0 ? 'Due today' : 'Due in ${days(-late)}',
            c.text,
            c.panel,
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: wash,
        borderRadius: BorderRadius.circular(BrandRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: 22, color: colour),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleMedium?.copyWith(color: colour)),
                if (hint != null) Text(hint),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
