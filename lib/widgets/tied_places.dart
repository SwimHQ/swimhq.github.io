import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import 'place_badge.dart';

/// One swim in a ranked list (Hall of Fame, Team Rankings).
class PlaceEntry {
  PlaceEntry({
    required this.place,
    required this.timeCs,
    required this.title,
    required this.meet,
    required this.date,
    this.endDate,
    this.detail = '',
    this.onTap,
    this.icon = Icons.edit_outlined,
  });
  final int place;
  final int timeCs;

  /// "Name - Club", a swimmer's name, or a relay team.
  final String title;
  final String meet;
  final DateTime date;
  final DateTime? endDate;

  /// An extra line above the meet, e.g. the relay swimmers.
  final String detail;
  final VoidCallback? onTap;

  /// Shown next to a tappable entry: a pencil, or a bin for delete.
  final IconData icon;

  String get meetLine =>
      '(${tidyMeetName(meet)} - ${formatDateRange(date, endDate)})';
}

/// Splits a ranked list into runs of the same place, so a tie (two 6th
/// places) shows as one place with both names. Ranks stay 1, 2, 2, 3.
List<List<T>> groupTies<T>(Iterable<T> items, int Function(T) placeOf) {
  final groups = <List<T>>[];
  for (final item in items) {
    if (groups.isNotEmpty && placeOf(groups.last.first) == placeOf(item)) {
      groups.last.add(item);
    } else {
      groups.add([item]);
    }
  }
  return groups;
}

/// The place in a small circle, the same width for 1 and 10.
Widget placeBadge(int place) => SizedBox(
  width: 28,
  child: PlaceBadge(
    place,
    radius: 13,
    style: TextStyle(fontSize: place >= 10 ? 11 : 13),
  ),
);

/// One place: the number on the left, the time in its own column on the
/// right, and every swimmer who has that place (with their meet) in
/// between.
class TiedPlaceTile extends StatelessWidget {
  const TiedPlaceTile(this.entries, {super.key, this.wrapTitle = false});
  final List<PlaceEntry> entries;
  final bool wrapTitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final first = entries.first;
    final hasEdit = entries.any((e) => e.onTap != null);
    Widget entry(PlaceEntry e) {
      final body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            e.title,
            style: theme.textTheme.bodyMedium,
            maxLines: wrapTitle ? 3 : 2,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            e.detail.isEmpty ? e.meetLine : '${e.detail}\n${e.meetLine}',
            style: theme.textTheme.bodySmall,
            maxLines: e.detail.isEmpty ? 1 : 3,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      );
      if (e.onTap == null) return body;
      return InkWell(
        onTap: e.onTap,
        child: Row(
          children: [
            Expanded(child: body),
            Icon(e.icon, size: 18),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          placeBadge(first.place),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < entries.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  entry(entries[i]),
                ],
              ],
            ),
          ),
          SizedBox(width: hasEdit ? 8 : 12),
          Text(
            formatSwimTime(first.timeCs),
            textAlign: TextAlign.right,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// A ranked list as tiles, ties grouped into one place.
List<Widget> tiedPlaceTiles(
  Iterable<PlaceEntry> entries, {
  bool wrapTitle = false,
}) => [
  for (final group in groupTies(entries, (e) => e.place))
    TiedPlaceTile(group, wrapTitle: wrapTitle),
];
