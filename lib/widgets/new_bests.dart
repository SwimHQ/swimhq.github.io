import 'package:material_ui/material_ui.dart';

import '../open_club.dart';
import '../club_extras.dart';
import '../logic.dart';
import '../models.dart';
import 'common.dart';

/// The club's new best times from the last 7 days, for swimmers to give
/// a 👏 or 🔥. Biggest time drop first; the list scrolls inside the card.
/// Shows nothing until the "high fives" SQL update has been run.
class NewBestsCard extends StatefulWidget {
  const NewBestsCard({super.key, required this.clubId});
  final String clubId;

  @override
  State<NewBestsCard> createState() => _NewBestsCardState();
}

class _NewBestsCardState extends State<NewBestsCard> {
  List<NewBest>? _bests;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await OpenClub.ready();
      final rows = await db.rpc(
        'club_new_bests',
        params: {'p_club_id': widget.clubId},
      );
      if (!mounted) return;
      setState(
        () => _bests = biggestDropFirst([
          for (final r in rows as List) NewBest.fromRow(r),
        ]),
      );
    } catch (_) {}
  }

  void _put(NewBest b) {
    if (!mounted) return;
    setState(
      () => _bests = [
        for (final o in _bests ?? const <NewBest>[])
          o.resultId == b.resultId ? b : o,
      ],
    );
  }

  /// Shows the change straight away, and puts it back if saving failed.
  Future<void> _give(NewBest b, String? kind) async {
    _put(b.withMine(kind));
    final ok = await runAction(
      context,
      () => db.rpc(
        'give_high_five',
        params: {'p_result_id': b.resultId, 'p_kind': kind},
      ),
    );
    if (!ok) _put(b);
  }

  @override
  Widget build(BuildContext context) {
    final bests = _bests;
    if (bests == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                bests.isEmpty
                    ? 'New best times'
                    : 'New best times (${bests.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (bests.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  ClubExtras.shown.highFives
                      ? 'When a teammate beats their best time, you can give '
                            'them a high five here.'
                      : 'When a teammate beats their best time, it shows '
                            'here.',
                ),
              )
            else
              NewBestsList(
                bests: bests,
                onGive: ClubExtras.shown.highFives ? _give : null,
              ),
          ],
        ),
      ),
    );
  }
}

/// Most seconds dropped first, whatever the event; newest first if tied.
List<NewBest> biggestDropFirst(Iterable<NewBest> bests) =>
    bests.toList()..sort((a, b) {
      final byDrop = b.droppedCs.compareTo(a.droppedCs);
      return byDrop != 0 ? byDrop : b.date.compareTo(a.date);
    });

/// The rows of [NewBestsCard]: who, the event and time, and the two
/// high five buttons. Scrolls by itself once it is taller than
/// [maxHeight], which leaves room on a phone to scroll the page too.
class NewBestsList extends StatefulWidget {
  const NewBestsList({super.key, required this.bests, required this.onGive});
  final List<NewBest> bests;

  /// Called with what to give, or null to take it back. Null when the club
  /// turned high fives off: no buttons.
  final void Function(NewBest best, String? kind)? onGive;

  /// About four and a half rows, so it is clear there is more below.
  static const maxHeight = 325.0;

  @override
  State<NewBestsList> createState() => _NewBestsListState();
}

class _NewBestsListState extends State<NewBestsList> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: NewBestsList.maxHeight),
    child: Scrollbar(
      controller: _scroll,
      thumbVisibility: true,
      child: ListView.builder(
        controller: _scroll,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: widget.bests.length,
        itemBuilder: (context, i) => _row(context, widget.bests[i]),
      ),
    ),
  );

  Widget _row(BuildContext context, NewBest b) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
    child: Row(
      children: [
        Expanded(child: _text(context, b)),
        if (widget.onGive case final onGive?) ...[
          const SizedBox(width: 8),
          for (final (kind, emoji, count, name) in [
            ('clap', '👏', b.claps, 'Clap'),
            ('fire', '🔥', b.fires, 'Fire'),
          ])
            _HighFive(
              emoji: emoji,
              count: count,
              label: '$name for ${b.swimmerName}, ${b.event.label}',
              given: b.mine == kind,
              onTap: b.isMe
                  ? null
                  : () => onGive(b, b.mine == kind ? null : kind),
            ),
        ],
      ],
    ),
  );

  Widget _text(BuildContext context, NewBest b) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          b.isMe ? '${b.swimmerName} (you)' : b.swimmerName,
          style: theme.textTheme.titleSmall,
        ),
        Text.rich(
          TextSpan(
            text:
                '${b.event.label} ${b.course.toUpperCase()}  ·  '
                '${formatSwimTime(b.timeCs)}  ',
            children: [
              TextSpan(
                text: '−${formatSwimTime(b.droppedCs)}',
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          style: theme.textTheme.bodyMedium,
        ),
        Text(
          '${tidyMeetName(b.meetName)}  ·  ${formatDayShort(b.date)}',
          style: muted,
        ),
      ],
    );
  }
}

/// One emoji button with its count. Filled when the swimmer gave it.
class _HighFive extends StatelessWidget {
  const _HighFive({
    required this.emoji,
    required this.count,
    required this.label,
    required this.given,
    required this.onTap,
  });
  final String emoji;
  final int count;
  final String label;
  final bool given;

  /// Null on the swimmer's own times.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: onTap != null,
      selected: given,
      label: '$label, $count',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 40),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: given ? scheme.primaryContainer : null,
            border: Border.all(
              color: given
                  ? scheme.primary
                  : onTap == null
                  ? Colors.transparent
                  : scheme.outlineVariant,
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 18)),
              if (count > 0) ...[const SizedBox(width: 4), Text('$count')],
            ],
          ),
        ),
      ),
    );
  }
}
