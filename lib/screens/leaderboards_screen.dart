import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/place_badge.dart';

/// Season leaderboards (Jan 1 to Dec 31): best on-time attendance and
/// most improved. Coaches, swimmers and parents all see them. Coaches can
/// hide the names from swimmers and parents before the end-of-season
/// awards; while hidden, coaches see the names blurred too and tap one to
/// reveal it.
class LeaderboardsScreen extends StatefulWidget {
  const LeaderboardsScreen({super.key, required this.club});
  final Membership club;

  @override
  State<LeaderboardsScreen> createState() => _LeaderboardsScreenState();
}

class _Boards {
  _Boards(this.attendance, this.improvement, this.namesHidden, this.hasGenders);
  final List<LeaderboardRow> attendance;
  final List<LeaderboardRow> improvement;
  final bool namesHidden;

  /// The database sends genders (Boys / Girls switch can show).
  final bool hasGenders;
}

class _LeaderboardsScreenState extends State<LeaderboardsScreen>
    with NewSeasonReload {
  @override
  void loadNewSeason() {
    _thisYear = dateOnly().year;
    _year = _thisYear;
    _showAll = false;
    _boards = _load();
  }

  late int _thisYear = DateTime.now().year;
  late int _year = _thisYear;
  bool _improved = false; // false = attendance board
  BoardGender _who = BoardGender.combined;
  bool _showAll = false;
  final Set<String> _revealed = {}; // coaches: names tapped open
  late Future<_Boards> _boards = _load();

  static const _top = 10;

  Future<_Boards> _load() async {
    final params = {'p_club_id': widget.club.clubId, 'p_year': _year};
    final results = await Future.wait<dynamic>([
      db.rpc('season_attendance_leaderboard', params: params),
      db.rpc('season_improvement_leaderboard', params: params),
      db
          .from('clubs')
          .select('leaderboard_names_hidden')
          .eq('id', widget.club.clubId)
          .maybeSingle(),
    ]);
    final hidden = (results[2] as Map?)?['leaderboard_names_hidden'] == true;
    final coach = widget.club.isCoach;
    return _Boards(
      leaderboardRows(results[0] as List, namesHidden: hidden, isCoach: coach),
      leaderboardRows(results[1] as List, namesHidden: hidden, isCoach: coach),
      hidden,
      leaderboardHasGenders(results[0] as List) ||
          leaderboardHasGenders(results[1] as List),
    );
  }

  void _reload() => setState(() {
    _boards = _load();
  });

  void _setYear(int year) => setState(() {
    _year = year;
    _showAll = false;
    _boards = _load();
  });

  Future<void> _setHidden(bool hidden) async {
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_leaderboard_names_hidden',
        params: {'p_club_id': widget.club.clubId, 'p_hidden': hidden},
      ),
      done: hidden
          ? 'Names hidden from swimmers and parents.'
          : 'Names showing for everyone again.',
    );
    if (ok && mounted) {
      _revealed.clear();
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Leaderboards'),
      ),
      body: FutureBuilder<_Boards>(
        future: _boards,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          final who = data.hasGenders ? _who : BoardGender.combined;
          final rows = leaderboardFor(
            _improved ? data.improvement : data.attendance,
            who,
            improved: _improved,
          );
          final shown = _showAll ? rows : rows.take(_top).toList();
          final theme = Theme.of(context);
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    _filters(data.hasGenders),
                    if (widget.club.isCoach)
                      SwitchListTile(
                        title: const Text('Hide names for the awards'),
                        subtitle: const Text(
                          'Swimmers and parents see places and scores but '
                          'no names. You see names blurred: tap one to '
                          'reveal it.',
                        ),
                        value: data.namesHidden,
                        onChanged: _setHidden,
                      )
                    else if (data.namesHidden)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Card(
                          child: ListTile(
                            leading: const Icon(Icons.visibility_off_outlined),
                            title: const Text(
                              'Names are hidden until the awards.',
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    if (rows.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          who != BoardGender.combined
                              ? 'No ${who == BoardGender.boys ? 'boys' : 'girls'} '
                                    'on this leaderboard in $_year yet.'
                              : _improved
                              ? 'No faster swims at meets in $_year yet.'
                              : 'No attendance marked in $_year yet.',
                        ),
                      )
                    else
                      for (final r in shown) _line(r, data.namesHidden),
                    if (!_showAll && rows.length > _top)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => setState(() => _showAll = true),
                            child: Text('Show all ${rows.length}'),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Text(
                        _improved
                            ? 'Points for every meet this season: in each event, '
                                  '(seed time - finals time) divided by the '
                                  'event length (50m = 0.5, 100m = 1, '
                                  '200m = 2, 400m = 4, 800m = 8, 1500m = 15). '
                                  'E.g. 32.00 to 31.00 in a 50 = 2 pts. Heats '
                                  'and finals both count (heats time - '
                                  'finals time for the final). No seed time, '
                                  'NT or a slower swim earns 0. Only '
                                  'official times count.'
                            : 'Season $_year (Jan 1 to Dec 31). Present and '
                                  'Competition count as on time; Late, '
                                  'Early-Up and Did not finish don\'t. '
                                  'Excused is left out. Extra sessions add '
                                  'half if on time, and are left out if not. '
                                  'Swimmers need at '
                                  'least half as many marked sessions as '
                                  'most teammates to be ranked.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _filters(bool hasGenders) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SegmentedButton<bool>(
            style: const ButtonStyle(
              visualDensity: VisualDensity(horizontal: -2, vertical: -3),
            ),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Attendance')),
              ButtonSegment(value: true, label: Text('Most improved')),
            ],
            selected: {_improved},
            onSelectionChanged: (s) => setState(() {
              _improved = s.first;
              _showAll = false;
            }),
          ),
          if (hasGenders)
            SegmentedButton<BoardGender>(
              key: const ValueKey('board-gender'),
              style: const ButtonStyle(
                visualDensity: VisualDensity(horizontal: -2, vertical: -3),
              ),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: BoardGender.combined,
                  label: Text('Combined'),
                ),
                ButtonSegment(value: BoardGender.boys, label: Text('Boys')),
                ButtonSegment(value: BoardGender.girls, label: Text('Girls')),
              ],
              selected: {_who},
              onSelectionChanged: (s) => setState(() {
                _who = s.first;
                _showAll = false;
              }),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Season before',
                onPressed: () => _setYear(_year - 1),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('Season $_year'),
              IconButton(
                tooltip: 'Next season',
                onPressed: _year >= _thisYear
                    ? null
                    : () => _setYear(_year + 1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(LeaderboardRow r, bool namesHidden) {
    final key = r.swimmerId ?? '';
    return LeaderboardLine(
      key: ValueKey('board-${r.place}-$key'),
      row: r,
      improved: _improved,
      blurred: r.nameHidden || (namesHidden && !_revealed.contains(key)),
      onReveal: widget.club.isCoach
          ? () => setState(() => _revealed.add(key))
          : null,
    );
  }
}

/// One place on a leaderboard: medal, name (blurred while the names are
/// hidden, tap to reveal), group, the counts and the score on the right.
/// Used by the Leaderboards screen and the dashboard card.
class LeaderboardLine extends StatelessWidget {
  const LeaderboardLine({
    super.key,
    required this.row,
    required this.improved,
    required this.blurred,
    this.onReveal,
    this.dense = false,
  });
  final LeaderboardRow row;

  /// true = most improved board; false = attendance board.
  final bool improved;

  /// Show the name blurred. Coaches can tap to reveal it with [onReveal];
  /// swimmers and parents get no name at all while it is hidden.
  final bool blurred;
  final VoidCallback? onReveal;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final theme = Theme.of(context);
    final name = Text(
      r.swimmerName ?? 'Hidden name',
      style: dense ? theme.textTheme.titleMedium : null,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return ListTile(
      // Inside a card, which has its own space at the sides.
      contentPadding: dense ? EdgeInsets.zero : null,
      minVerticalPadding: dense ? 6 : null,
      minTileHeight: dense ? 54 : null,
      horizontalTitleGap: dense ? 12 : null,
      onTap: !r.nameHidden && blurred ? onReveal : null,
      leading: PlaceBadge(r.place, radius: dense ? 15 : 14),
      minLeadingWidth: dense ? 30 : null,
      title: blurred
          ? ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: ExcludeSemantics(child: name),
            )
          : name,
      subtitle: Text(
        [
          if (!blurred && r.groupName != null) r.groupName!,
          improved ? improvementBoardLine(r) : attendanceBoardLine(r),
        ].join(' · '),
        style: dense ? quietText(context) : null,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(
        improved ? formatPoints(r.points) : formatPercent(r.percent),
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.bold,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
