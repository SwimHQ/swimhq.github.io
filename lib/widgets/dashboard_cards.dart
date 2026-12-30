import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../open_club.dart';
import '../season_rules.dart';
import '../logic.dart';
import '../models.dart';
import '../season_watch.dart';
import '../screens/leaderboards_screen.dart';
import '../screens/team_bests_screen.dart';
import '../screens/team_records_screen.dart';
import '../settings/settings_button.dart';
import 'brand_parts.dart';
import 'common.dart';
import 'place_badge.dart';

/// One page of a card: the event, then its top 5 lines.
typedef EventPage = (String title, List<Widget> lines);

/// One event at a time, picked in the Event menu (next to the other
/// [menus]), with the arrows and "3 / 18" underneath, or by swiping left
/// or right. Mouse dragging works too (web).
class EventPages extends StatefulWidget {
  const EventPages({
    super.key,
    required this.pages,
    required this.empty,
    this.menus = const [],
    this.swipe = true,
  });
  final List<EventPage> pages;

  /// Shown when there are no pages.
  final String empty;

  /// The other things to pick: course, gender, age.
  final List<Widget> menus;

  /// False where swiping already does something else: then only the menu
  /// and the arrows change the event.
  final bool swipe;

  @override
  State<EventPages> createState() => _EventPagesState();
}

class _EventPagesState extends State<EventPages> {
  final _controller = PageController();
  int _index = 0;
  String? _title; // the event on screen, kept when the filters change

  @override
  void didUpdateWidget(EventPages old) {
    super.didUpdateWidget(old);
    // Stay on the same event when it is still there; else go to the first.
    final found = widget.pages.indexWhere((p) => p.$1 == _title);
    final index = found < 0 ? 0 : found;
    if (index != _index || found < 0) {
      _index = index;
      _title = widget.pages.isEmpty ? null : widget.pages[index].$1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_controller.hasClients) _controller.jumpToPage(index);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int index) => _controller.animateToPage(
    index,
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOut,
  );

  Widget _arrow(IconData icon, String tooltip, VoidCallback? onPressed) =>
      IconButton(
        tooltip: tooltip,
        constraints: const BoxConstraints(
          minWidth: tapHeight,
          minHeight: tapHeight,
        ),
        icon: Icon(icon),
        onPressed: onPressed,
      );

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    if (pages.isNotEmpty) _title ??= pages.first.$1;
    final index = pages.isEmpty ? 0 : _index.clamp(0, pages.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PickMenus(
          menus: [
            if (pages.isNotEmpty)
              PickMenu<int>(
                label: 'Event',
                options: [for (final (i, p) in pages.indexed) (i, p.$1)],
                selected: index,
                onSelected: (i) => _controller.jumpToPage(i),
              ),
            ...widget.menus,
          ],
        ),
        const SizedBox(height: 4),
        if (pages.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(widget.empty),
          )
        else ...[
          Stack(
            children: [
              // Every event, unseen, only to make room for the tallest.
              for (final p in pages)
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: LinedRows(rows: p.$2),
                ),
              Positioned.fill(
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                  child: PageView.builder(
                    controller: _controller,
                    physics: widget.swipe
                        ? null
                        : const NeverScrollableScrollPhysics(),
                    itemCount: pages.length,
                    onPageChanged: (i) => setState(() {
                      _index = i;
                      _title = pages[i].$1;
                    }),
                    itemBuilder: (context, i) => Align(
                      alignment: Alignment.topCenter,
                      child: LinedRows(rows: pages[i].$2),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _arrow(
                Icons.chevron_left,
                'Previous event',
                index > 0 ? () => _go(index - 1) : null,
              ),
              Text('${index + 1} / ${pages.length}'),
              _arrow(
                Icons.chevron_right,
                'Next event',
                index < pages.length - 1 ? () => _go(index + 1) : null,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A medal, the swimmer (or relay swimmers) with the meet and date
/// underneath, and the time.
Widget placeLine({
  required int place,
  required int timeCs,
  required String name,
  required String meet,
  required DateTime date,
  DateTime? endDate,
}) => Builder(
  builder: (context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              PlaceBadge(place, radius: 15),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(height: 1.3),
                    ),
                    Text(
                      '${tidyMeetName(meet)}, ${formatDateRange(date, endDate)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: quietText(context).copyWith(height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                formatSwimTime(timeCs),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  },
);

/// The "See all" link in a card's heading.
Widget _seeAll(VoidCallback onPressed) =>
    CardLink(label: 'See all', onPressed: onPressed);

/// Screens at least this wide show two cards next to each other.
const sideBySideWidth = 760.0;

/// A titled row of two dashboard cards: next to each other on wide
/// screens, one above the other on phones.
class SideBySide extends StatelessWidget {
  const SideBySide({
    super.key,
    this.title,
    required this.left,
    this.right,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    this.gap = 12,
    this.sameHeight = false,
  });
  final String? title;
  final Widget left;

  /// Nothing on the right: [left] takes the whole width.
  final Widget? right;
  final EdgeInsets padding;

  /// Between the two cards.
  final double gap;

  /// Next to each other, the shorter card grows as tall as the other.
  final bool sameHeight;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Semantics(
                container: true,
                header: true,
                child: Text(
                  title!,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
          LayoutBuilder(
            builder: (context, box) => right == null
                ? left
                : box.maxWidth < sideBySideWidth
                ? Column(
                    children: [
                      left,
                      SizedBox(height: gap),
                      right!,
                    ],
                  )
                : sameHeight
                ? EqualHeights(gap: gap, children: [left, right!])
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: left),
                      SizedBox(width: gap),
                      Expanded(child: right!),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Two or more children in a row, equally wide, all as tall as the tallest.
/// (IntrinsicHeight guesses heights and gets it wrong for the attendance
/// card's buttons and slider, so this measures by really laying out.)
class EqualHeights extends MultiChildRenderObjectWidget {
  const EqualHeights({super.key, required this.gap, required super.children});
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEqualHeights(gap);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RenderEqualHeights).gap = gap;
}

class _EqualHeightsParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderEqualHeights extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _EqualHeightsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _EqualHeightsParentData> {
  _RenderEqualHeights(this._gap);
  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EqualHeightsParentData) {
      child.parentData = _EqualHeightsParentData();
    }
  }

  @override
  void performLayout() {
    final children = getChildrenAsList();
    final width =
        (constraints.maxWidth - _gap * (children.length - 1)) / children.length;
    var height = 0.0;
    for (final c in children) {
      c.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      if (c.size.height > height) height = c.size.height;
    }
    for (final (i, c) in children.indexed) {
      // A minimum, not a fixed height: a child with a fixed height wouldn't
      // tell us when it grows later (e.g. when its numbers arrive).
      c.layout(
        BoxConstraints(minWidth: width, maxWidth: width, minHeight: height),
        parentUsesSize: true,
      );
      (c.parentData! as _EqualHeightsParentData).offset = Offset(
        (width + _gap) * i,
        0,
      );
    }
    size = constraints.constrain(Size(constraints.maxWidth, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// [child] with the Individual / Relays buttons above it, if there are any.
Widget _under(Widget? switcher, Widget child) => switcher == null
    ? child
    : Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [switcher, const SizedBox(height: 12), child],
      );

const _courses = [('lcm', 'LCM'), ('scm', 'SCM')];
const _bothGenders = [('female', 'Female'), ('male', 'Male')];
const _relayGenders = [..._bothGenders, ('mixed', 'Mixed')];

/// The LCM / SCM and Female / Male (/ Mixed) menus.
List<Widget> _courseAndGender({
  required String course,
  required ValueChanged<String> onCourse,
  required String gender,
  required ValueChanged<String> onGender,
  List<(String, String)> genders = _bothGenders,
}) => [
  PickMenu(
    label: 'Course',
    options: _courses,
    selected: course,
    onSelected: onCourse,
  ),
  PickMenu(
    label: 'Gender',
    options: genders,
    selected: gender,
    onSelected: onGender,
  ),
];

/// The relay Age menu: All-time, 12 & Under, 13 & Over.
Widget _relayCategoryPicker(String? value, ValueChanged<String?> onPick) =>
    PickMenu<String?>(
      label: 'Age',
      options: [
        (null, 'All-time'),
        for (final (v, label) in relayCategories) (v, label),
      ],
      selected: value,
      onSelected: onPick,
    );

/// A relay's swimmers for a card line: "Ana Lee, Bea Cruz, ...".
String _relayNames(RelayRecord r) =>
    r.swimmers.isEmpty ? 'Relay team' : r.swimmers.join(', ');

/// Hall of Fame on the dashboard: course, gender and age on top, then
/// one event at a time with its top 5.
class TeamRecordsCard extends StatefulWidget {
  const TeamRecordsCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
    this.switcher,
    this.swipe = true,
  });
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  /// Shown under the title: the Individual / Relays buttons.
  final Widget? switcher;

  /// Whether swiping changes the event, see [EventPages.swipe].
  final bool swipe;

  @override
  State<TeamRecordsCard> createState() => _TeamRecordsCardState();
}

class _TeamRecordsCardState extends State<TeamRecordsCard> {
  late Future<List<TeamRecord>> _records = _load();
  String _course = 'lcm';
  String _gender = 'female';
  int? _age; // null = all-time

  Future<List<TeamRecord>> _load() async {
    // Page by page: a club's records can pass Supabase's 1000-row limit.
    final rows = await rpcAllRows(
      'team_records',
      params: {'p_club_id': widget.club.clubId},
    );
    return [for (final r in rows) TeamRecord.fromRow(r)];
  }

  @override
  void didUpdateWidget(TeamRecordsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _records = _load();
  }

  @override
  Widget build(BuildContext context) {
    return TitledCard(
      title: 'Hall of Fame',
      action: _seeAll(
        () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TeamRecordsScreen(club: widget.club),
          ),
        ),
      ),
      child: _under(
        widget.switcher,
        FutureBuilder<List<TeamRecord>>(
          future: _records,
          builder: (context, snapshot) {
            final records = snapshot.data;
            if (records == null) {
              return LoadState(
                error: snapshot.error,
                onRetry: () => setState(() {
                  _records = _load();
                }),
              );
            }
            final ages = recordAges(records, _gender);
            if (_age != null && !ages.contains(_age)) _age = null;
            final pages = [
              for (final (event, list) in recordsByEvent(
                records,
                course: _course,
                gender: _gender,
                age: _age,
              ))
                (
                  event.label,
                  [
                    for (final r in list)
                      placeLine(
                        place: r.place,
                        timeCs: r.timeCs,
                        name: r.swimmerName,
                        meet: r.meetName,
                        date: r.date,
                        endDate: r.endDate,
                      ),
                  ],
                ),
            ];
            return EventPages(
              swipe: widget.swipe,
              menus: [
                ..._courseAndGender(
                  course: _course,
                  onCourse: (c) => setState(() => _course = c),
                  gender: _gender,
                  onGender: (g) => setState(() => _gender = g),
                ),
                PickMenu<int?>(
                  label: 'Age',
                  options: [
                    (null, 'All-time'),
                    for (final a in ages) (a, 'Age $a'),
                  ],
                  selected: _age,
                  onSelected: (v) => setState(() => _age = v),
                ),
              ],
              pages: pages,
              empty: 'No ${_course.toUpperCase()} records here yet.',
            );
          },
        ),
      ),
    );
  }
}

class _BestsData {
  _BestsData(this.results, this.swimmers);
  final List<SwimResult> results;
  final List<Swimmer> swimmers; // active, see rankedSwimmers
}

/// Team Rankings on the dashboard, in the same style as Hall of Fame: the
/// fastest 5 swimmers in the club now, per event.
class TeamBestsCard extends StatefulWidget {
  const TeamBestsCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
    this.switcher,
    this.swipe = true,
  });
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  /// Shown under the title: the Individual / Relays buttons.
  final Widget? switcher;

  /// Whether swiping changes the event, see [EventPages.swipe].
  final bool swipe;

  @override
  State<TeamBestsCard> createState() => _TeamBestsCardState();
}

class _TeamBestsCardState extends State<TeamBestsCard> {
  late Future<_BestsData> _data = _load();
  String _course = 'lcm';
  String _gender = 'female';
  int? _ageGroup; // index into ageGroups; null = all ages

  Future<_BestsData> _load() async {
    await OpenClub.ready();
    // The club may have fewer age groups now.
    if ((_ageGroup ?? 0) >= ageGroups.length) _ageGroup = null;
    final rows = await Future.wait([
      _bestTimes(),
      db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', widget.club.clubId)
          .eq('status', 'active'),
      db.from('groups').select().eq('club_id', widget.club.clubId),
    ]);
    return _BestsData(
      [for (final r in rows[0]) SwimResult.fromRow(r)],
      rankedSwimmers(
        [for (final r in rows[1]) Swimmer.fromRow(r)],
        [for (final r in rows[2]) Group.fromRow(r)],
      ),
    );
  }

  /// Each current swimmer's best time per event. Asks the database for
  /// just the bests (club_best_times), page by page, because Supabase
  /// sends at most 1000 rows at once. Falls back to every time in the
  /// club if that SQL step hasn't been run yet.
  Future<List<Map<String, dynamic>>> _bestTimes() async {
    try {
      return await rpcAllRows(
        'club_best_times',
        params: {'p_club_id': widget.club.clubId},
      );
    } on PostgrestException {
      return selectAllRows(
        () => db
            .from('swim_results')
            .select(swimResultColumns)
            .eq('club_id', widget.club.clubId)
            .order('id'),
      );
    }
  }

  @override
  void didUpdateWidget(TeamBestsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _data = _load();
  }

  @override
  Widget build(BuildContext context) {
    return TitledCard(
      title: 'Team Rankings',
      action: _seeAll(
        () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => TeamBestsScreen(club: widget.club)),
        ),
      ),
      child: _under(
        widget.switcher,
        FutureBuilder<_BestsData>(
          future: _data,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data == null) {
              return LoadState(
                error: snapshot.error,
                onRetry: () => setState(() {
                  _data = _load();
                }),
              );
            }
            final pages = [
              for (final (event, list) in teamBestsByEvent(
                data.results,
                data.swimmers,
                course: _course,
                gender: _gender,
                ageGroup: _ageGroup,
              ))
                (
                  event.label,
                  [
                    for (final t in list)
                      placeLine(
                        place: t.place,
                        timeCs: t.best.timeCs,
                        name: t.swimmer.listName,
                        meet: t.best.meetName,
                        date: t.best.date,
                        endDate: t.best.endDate,
                      ),
                  ],
                ),
            ];
            return EventPages(
              swipe: widget.swipe,
              menus: [
                ..._courseAndGender(
                  course: _course,
                  onCourse: (c) => setState(() => _course = c),
                  gender: _gender,
                  onGender: (g) => setState(() => _gender = g),
                ),
                PickMenu<int?>(
                  label: 'Age',
                  options: [
                    (null, 'All ages'),
                    for (final (i, a) in ageGroups.indexed) (i, a.$1),
                  ],
                  selected: _ageGroup,
                  onSelected: (v) => setState(() => _ageGroup = v),
                ),
              ],
              pages: pages,
              empty:
                  'No ${_course.toUpperCase()} times for these swimmers '
                  'yet.',
            );
          },
        ),
      ),
    );
  }
}

/// Hall of Fame relays on the dashboard: the club's 5 fastest relays ever
/// in each relay event, for one course and Female / Male / Mixed.
class RelayRecordsCard extends StatefulWidget {
  const RelayRecordsCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
    this.switcher,
    this.swipe = true,
  });
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  /// Shown under the title: the Individual / Relays buttons.
  final Widget? switcher;

  /// Whether swiping changes the event, see [EventPages.swipe].
  final bool swipe;

  @override
  State<RelayRecordsCard> createState() => _RelayRecordsCardState();
}

class _RelayRecordsCardState extends State<RelayRecordsCard> {
  late Future<List<RelayRecord>> _relays = _load();
  String _course = 'lcm';
  String _gender = 'female';
  String? _category; // '12U' or '13O'; null = all relays

  /// The top 5 in each age category, or null until that SQL step is run.
  List<RelayRecord>? _byCategory;

  Future<List<RelayRecord>> _load() async {
    final rows = await rpcAllRows(
      'team_relay_records',
      params: {'p_club_id': widget.club.clubId},
    );
    try {
      _byCategory = [
        for (final r in await rpcAllRows(
          'team_relay_category_records',
          params: {'p_club_id': widget.club.clubId},
        ))
          RelayRecord.fromRow(r),
      ];
    } on PostgrestException {
      _byCategory = null;
    }
    return [for (final r in rows) RelayRecord.fromRow(r)];
  }

  @override
  void didUpdateWidget(RelayRecordsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _relays = _load();
  }

  @override
  Widget build(BuildContext context) {
    return TitledCard(
      title: 'Hall of Fame',
      action: _seeAll(
        () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TeamRecordsScreen(club: widget.club, relays: true),
          ),
        ),
      ),
      child: _under(
        widget.switcher,
        FutureBuilder<List<RelayRecord>>(
          future: _relays,
          builder: (context, snapshot) {
            final relays = snapshot.data;
            if (relays == null) {
              return LoadState(
                error: snapshot.error,
                onRetry: () => setState(() {
                  _relays = _load();
                }),
              );
            }
            return EventPages(
              swipe: widget.swipe,
              menus: [
                ..._courseAndGender(
                  course: _course,
                  onCourse: (c) => setState(() => _course = c),
                  gender: _gender,
                  onGender: (g) => setState(() => _gender = g),
                  genders: _relayGenders,
                ),
                if (_byCategory != null)
                  _relayCategoryPicker(
                    _category,
                    (v) => setState(() => _category = v),
                  ),
              ],
              pages: _relayPages(
                relaysByEvent(
                  _category == null || _byCategory == null
                      ? relays
                      : _byCategory!.where((r) => r.category == _category),
                  course: _course,
                  gender: _gender,
                ),
              ),
              empty: 'No ${_course.toUpperCase()} relays here yet.',
            );
          },
        ),
      ),
    );
  }
}

/// Pages for relay events: each relay's place, time and swimmers.
List<EventPage> _relayPages(List<(String, List<RelayRecord>)> groups) => [
  for (final (label, list) in groups)
    (
      label,
      [
        for (final r in list)
          placeLine(
            place: r.place,
            timeCs: r.timeCs,
            name: _relayNames(r),
            meet: r.meetName,
            date: r.date,
            endDate: r.endDate,
          ),
      ],
    ),
];

class _RelayData {
  _RelayData(this.relays, this.swimmers);
  final List<RelayRecord> relays;
  final List<Swimmer> swimmers; // active, see rankedSwimmers
}

/// Team Rankings relays on the dashboard: the fastest relays swum by
/// swimmers who are all still in the club and in the rankings, top 5 per
/// relay event.
class RelayRankingsCard extends StatefulWidget {
  const RelayRankingsCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
    this.gender = 'female',
    this.switcher,
    this.swipe = true,
  });
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  /// The gender it opens on.
  final String gender;

  /// Shown under the title: the Individual / Relays buttons.
  final Widget? switcher;

  /// Whether swiping changes the event, see [EventPages.swipe].
  final bool swipe;

  @override
  State<RelayRankingsCard> createState() => _RelayRankingsCardState();
}

class _RelayRankingsCardState extends State<RelayRankingsCard> {
  late Future<_RelayData> _data = _load();
  String _course = 'lcm';
  late String _gender = widget.gender;
  String? _category; // '12U' or '13O'; null = all relays

  Future<_RelayData> _load() async {
    final rows = await Future.wait([
      // Page by page: Supabase sends at most 1000 rows at once.
      selectAllRows(
        () => db
            .from('relay_results')
            .select(relayResultColumns)
            .eq('club_id', widget.club.clubId)
            .order('id'),
      ),
      db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', widget.club.clubId)
          .eq('status', 'active'),
      db.from('groups').select().eq('club_id', widget.club.clubId),
    ]);
    return _RelayData(
      [for (final r in rows[0]) RelayRecord.fromRelayRow(r)],
      rankedSwimmers(
        [for (final r in rows[1]) Swimmer.fromRow(r)],
        [for (final r in rows[2]) Group.fromRow(r)],
      ),
    );
  }

  @override
  void didUpdateWidget(RelayRankingsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _data = _load();
  }

  @override
  Widget build(BuildContext context) {
    return TitledCard(
      title: 'Team Rankings',
      // As tall as the "See all" beside it, so the two cards line up.
      action: const SizedBox(height: tapHeight),
      child: _under(
        widget.switcher,
        FutureBuilder<_RelayData>(
          future: _data,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data == null) {
              return LoadState(
                error: snapshot.error,
                onRetry: () => setState(() {
                  _data = _load();
                }),
              );
            }
            return EventPages(
              swipe: widget.swipe,
              menus: [
                ..._courseAndGender(
                  course: _course,
                  onCourse: (c) => setState(() => _course = c),
                  gender: _gender,
                  onGender: (g) => setState(() => _gender = g),
                  genders: _relayGenders,
                ),
                _relayCategoryPicker(
                  _category,
                  (v) => setState(() => _category = v),
                ),
              ],
              pages: _relayPages(
                teamRelayRankings(
                  data.relays,
                  data.swimmers,
                  course: _course,
                  gender: _gender,
                  category: _category,
                ),
              ),
              empty:
                  'No ${_course.toUpperCase()} relays by today\'s '
                  'swimmers yet.',
            );
          },
        ),
      ),
    );
  }
}

class _Boards {
  _Boards(this.attendance, this.improvement, this.namesHidden);
  final List<LeaderboardRow> attendance;
  final List<LeaderboardRow> improvement;
  final bool namesHidden;
}

/// The season leaderboards on the dashboard: the top 5 for on-time
/// attendance or most improved this season. While a coach has hidden the
/// names for the awards, they show blurred here too (tap to reveal). Coaches
/// hide and show the names with the switch here.
class LeaderboardsCard extends StatefulWidget {
  const LeaderboardsCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
  });
  final Membership club;

  /// Goes up when the dashboard is pulled down to refresh.
  final int refreshCount;

  @override
  State<LeaderboardsCard> createState() => _LeaderboardsCardState();
}

class _LeaderboardsCardState extends State<LeaderboardsCard>
    with NewSeasonReload {
  @override
  void loadNewSeason() => _boards = _load();

  late Future<_Boards> _boards = _load();
  bool _improved = false; // false = attendance board
  final Set<String> _revealed = {}; // names tapped open

  static const _top = topPlaces;

  Future<_Boards> _load() async {
    await OpenClub.ready();
    final params = {
      'p_club_id': widget.club.clubId,
      'p_year': SeasonRules.shown.seasonOf(),
    };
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
    );
  }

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
      setState(() {
        _revealed.clear();
        _boards = _load();
      });
    }
  }

  @override
  void didUpdateWidget(LeaderboardsCard old) {
    super.didUpdateWidget(old);
    if (old.refreshCount != widget.refreshCount) _boards = _load();
  }

  @override
  Widget build(BuildContext context) {
    return TitledCard(
      title: 'Leaderboards',
      action: _seeAll(
        () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LeaderboardsScreen(club: widget.club),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButtonRow<bool>(
            options: const [(false, 'Attendance'), (true, 'Most improved')],
            selected: _improved,
            onSelected: (v) => setState(() => _improved = v),
          ),
          const SizedBox(height: 8),
          Text(
            'Season ${SeasonRules.shown.name(SeasonRules.shown.seasonOf())}, '
            'whole club',
            style: quietText(context),
          ),
          FutureBuilder<_Boards>(
            future: _boards,
            builder: (context, snapshot) {
              final data = snapshot.data;
              if (data == null) {
                return LoadState(
                  error: snapshot.error,
                  onRetry: () => setState(() {
                    _boards = _load();
                  }),
                );
              }
              final rows = _improved ? data.improvement : data.attendance;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.club.isCoach)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Hide names for the awards'),
                      subtitle: Text(
                        data.namesHidden
                            ? 'Swimmers and parents see no names. Tap a '
                                  'blurred name to reveal it.'
                            : 'Swimmers and parents can see the names.',
                        style: smallPrint(context),
                      ),
                      value: data.namesHidden,
                      onChanged: _setHidden,
                    )
                  else if (data.namesHidden)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.visibility_off_outlined, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Names are hidden until the awards.',
                              style: smallPrint(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        _improved
                            ? 'No faster swims at meets this season yet.'
                            : 'No attendance marked this season yet.',
                      ),
                    ),
                  LinedRows(
                    rows: [
                      for (final r in rows.take(_top))
                        LeaderboardLine(
                          key: ValueKey('dash-board-${r.place}-${r.swimmerId}'),
                          row: r,
                          improved: _improved,
                          dense: true,
                          blurred:
                              r.nameHidden ||
                              (data.namesHidden &&
                                  !_revealed.contains(r.swimmerId)),
                          onReveal: widget.club.isCoach
                              ? () => setState(
                                  () => _revealed.add(r.swimmerId ?? ''),
                                )
                              : null,
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Hall of Fame for the coaches: individual events and relays in one card,
/// with a button for each.
class HallOfFameCard extends StatelessWidget {
  const HallOfFameCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
    this.swipe = true,
  });
  final Membership club;
  final int refreshCount;
  final bool swipe;

  @override
  Widget build(BuildContext context) => _IndividualOrRelays(
    individual: (switcher) => TeamRecordsCard(
      club: club,
      refreshCount: refreshCount,
      switcher: switcher,
      swipe: swipe,
    ),
    relays: (switcher) => RelayRecordsCard(
      club: club,
      refreshCount: refreshCount,
      switcher: switcher,
      swipe: swipe,
    ),
  );
}

/// Team Rankings for the coaches, relays included, like [HallOfFameCard].
class TeamRankingsCard extends StatelessWidget {
  const TeamRankingsCard({
    super.key,
    required this.club,
    this.refreshCount = 0,
    this.swipe = true,
  });
  final Membership club;
  final int refreshCount;
  final bool swipe;

  @override
  Widget build(BuildContext context) => _IndividualOrRelays(
    individual: (switcher) => TeamBestsCard(
      club: club,
      refreshCount: refreshCount,
      switcher: switcher,
      swipe: swipe,
    ),
    relays: (switcher) => RelayRankingsCard(
      club: club,
      refreshCount: refreshCount,
      switcher: switcher,
      swipe: swipe,
    ),
  );
}

/// One of two cards, picked with the Individual / Relays buttons they both
/// get. The relays load the first time they are opened; after that both
/// remember what was picked in them.
class _IndividualOrRelays extends StatefulWidget {
  const _IndividualOrRelays({required this.individual, required this.relays});
  final Widget Function(Widget switcher) individual;
  final Widget Function(Widget switcher) relays;

  @override
  State<_IndividualOrRelays> createState() => _IndividualOrRelaysState();
}

class _IndividualOrRelaysState extends State<_IndividualOrRelays> {
  bool _relays = false;
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    final switcher = ButtonRow<bool>(
      options: const [(false, 'Individual'), (true, 'Relays')],
      selected: _relays,
      onSelected: (v) => setState(() {
        _relays = v;
        _opened = _opened || v;
      }),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Offstage(offstage: _relays, child: widget.individual(switcher)),
        if (_opened)
          Offstage(offstage: !_relays, child: widget.relays(switcher)),
      ],
    );
  }
}

/// The Team tab's rows for swimmers and parents: Hall of Fame, then (for
/// swimmers) Team Rankings and Relay rankings. Each opens full screen on
/// [gender]. Parents don't get the rankings ([showRankings] false).
class ClubBoardLinks extends StatelessWidget {
  const ClubBoardLinks({
    super.key,
    required this.club,
    required this.gender,
    required this.showRankings,
  });
  final Membership club;
  final String gender;
  final bool showRankings;

  @override
  Widget build(BuildContext context) {
    final colour = Theme.of(context).colorScheme.primary;
    Widget row(
      IconData icon,
      String title,
      String subtitle,
      WidgetBuilder page,
    ) => ListTile(
      leading: Icon(icon, color: colour),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: page)),
    );
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row(
              Icons.emoji_events_outlined,
              'Hall of Fame',
              'The club\'s fastest times ever, with relays',
              (_) => TeamRecordsScreen(club: club, gender: gender),
            ),
            if (showRankings) ...[
              row(
                Icons.format_list_numbered,
                'Team Rankings',
                'The fastest swimmers in the club now',
                (_) => TeamBestsScreen(club: club, gender: gender),
              ),
              row(
                Icons.groups_outlined,
                'Relay rankings',
                'The fastest relays by today\'s swimmers',
                (_) => Scaffold(
                  appBar: AppBar(
                    actions: const [TopBarEnd()],
                    title: const Text('Relay rankings'),
                  ),
                  body: PageWidth(
                    child: ListView(
                      padding: const EdgeInsets.all(12),
                      children: [RelayRankingsCard(club: club, gender: gender)],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
