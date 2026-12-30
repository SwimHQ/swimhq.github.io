import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import '../widgets/attendance_dashboard.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/dashboard_cards.dart';
import '../widgets/dues_summary_card.dart';
import 'today_tab.dart';

// The pages behind the rows of the coaches' Team Dashboard (today_tab.dart).

/// A page of cards that loads again when pulled down.
class _CardsPage extends StatelessWidget {
  const _CardsPage({
    required this.title,
    required this.onRefresh,
    required this.children,
  });
  final String title;
  final VoidCallback onRefresh;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: const [TopBarEnd()]),
    body: PageWidth(
      child: RefreshIndicator(
        onRefresh: () async => onRefresh(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: children,
        ),
      ),
    ),
  );
}

/// The attendance summary, and the next training sessions.
class AttendancePage extends StatefulWidget {
  const AttendancePage({super.key, required this.club});
  final Membership club;

  @override
  State<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends State<AttendancePage> {
  late Future<List<SessionOverview>> _coming = _load();
  int _refreshCount = 0;

  Future<List<SessionOverview>> _load() async {
    final today = dateOnly();
    return upcomingSessions(
      await loadOverview(
        widget.club.clubId,
        today,
        today.add(const Duration(days: 14)),
      ),
    );
  }

  void _refresh() => setState(() {
    _coming = _load();
    _refreshCount++;
  });

  @override
  Widget build(BuildContext context) => _CardsPage(
    title: 'Attendance',
    onRefresh: _refresh,
    children: [
      AttendanceDashboard(club: widget.club, refreshCount: _refreshCount),
      const SizedBox(height: 16),
      TitledCard(
        title: 'Upcoming training',
        child: FutureBuilder<List<SessionOverview>>(
          future: _coming,
          builder: (context, snapshot) {
            final coming = snapshot.data;
            if (coming == null) {
              return LoadState(error: snapshot.error, onRetry: _refresh);
            }
            if (coming.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No training in the next two weeks.'),
              );
            }
            return LinedRows(
              rows: [
                for (final s in coming)
                  SessionAttendanceTile(
                    session: s,
                    showDate: true,
                    padding: EdgeInsets.zero,
                    onTap: () async {
                      if (await openAttendance(context, widget.club, s) &&
                          mounted) {
                        _refresh();
                      }
                    },
                  ),
              ],
            );
          },
        ),
      ),
    ],
  );
}

/// Sessions of the last 7 days that still need attendance, by group.
class MissedAttendancePage extends StatefulWidget {
  const MissedAttendancePage({super.key, required this.club});
  final Membership club;

  @override
  State<MissedAttendancePage> createState() => _MissedAttendancePageState();
}

class _MissedAttendancePageState extends State<MissedAttendancePage> {
  late Future<List<(String, List<SessionOverview>)>> _missed = _load();
  int _refreshCount = 0;

  Future<List<(String, List<SessionOverview>)>> _load() async {
    final today = dateOnly();
    return missedSessions(
      await loadOverview(
        widget.club.clubId,
        today.subtract(const Duration(days: 7)),
        today,
      ),
    );
  }

  void _refresh() => setState(() {
    _missed = _load();
    _refreshCount++;
  });

  Future<void> _open(SessionOverview s) async {
    if (await openAttendance(context, widget.club, s) && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => _CardsPage(
    title: 'Sessions not taken',
    onRefresh: _refresh,
    children: [
      TitledCard(
        title: 'Attendance reminder',
        child: FutureBuilder<List<(String, List<SessionOverview>)>>(
          future: _missed,
          builder: (context, snapshot) {
            final missed = snapshot.data;
            if (missed == null) {
              return LoadState(error: snapshot.error, onRetry: _refresh);
            }
            if (missed.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      size: 20,
                      color: BrandPalette.of(context).success,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('All caught up for the last 7 days.'),
                    ),
                  ],
                ),
              );
            }
            final count = missed.fold(0, (n, g) => n + g.$2.length);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '$count ${count == 1 ? 'session' : 'sessions'} not taken '
                  'in the last 7 days',
                  style: quietText(context),
                ),
                LinedRows(
                  rows: [
                    for (final (group, list) in missed)
                      ReminderGroupTile(
                        // A new key after each refresh so groups start
                        // closed.
                        key: ValueKey('${list.first.groupId}-$_refreshCount'),
                        group: group,
                        sessions: list,
                        onOpen: _open,
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    ],
  );
}

/// This month's dues. Only opened by coaches who may see them.
class PaymentsPage extends StatefulWidget {
  const PaymentsPage({super.key, required this.club});
  final Membership club;

  @override
  State<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends State<PaymentsPage> {
  int _refreshCount = 0;

  @override
  Widget build(BuildContext context) => _CardsPage(
    title: 'Payments',
    onRefresh: () => setState(() => _refreshCount++),
    children: [
      DuesSummaryCard(key: ValueKey(_refreshCount), club: widget.club),
    ],
  );
}

/// Hall of Fame, Team Rankings and the season leaderboards. On phones one
/// at a time: swipe left or right, or tap its name. Each loads the first
/// time it is opened. On computers they sit next to each other.
class RecordsPage extends StatefulWidget {
  const RecordsPage({super.key, required this.club, this.start = 0});
  final Membership club;

  /// Which one opens first: 0, 1 or 2.
  final int start;

  /// Screens at least this wide show all three next to each other.
  static const allThreeWidth = 1100.0;

  @override
  State<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends State<RecordsPage> {
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= RecordsPage.allThreeWidth;
    final club = widget.club;
    const title = Text('Records and rankings');
    final cards = <Widget Function(int refreshCount)>[
      // While swiping changes the card, it can't also change the event.
      (n) => HallOfFameCard(club: club, refreshCount: n, swipe: wide),
      (n) => TeamRankingsCard(club: club, refreshCount: n, swipe: wide),
      (n) => LeaderboardsCard(club: club, refreshCount: n),
    ];
    if (wide) {
      return Scaffold(
        appBar: AppBar(title: title, actions: const [TopBarEnd()]),
        body: _Refreshable(
          padding: 24,
          builder: (n) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, card) in cards.indexed) ...[
                if (i > 0) const SizedBox(width: 20),
                Expanded(child: card(n)),
              ],
            ],
          ),
        ),
      );
    }
    return DefaultTabController(
      length: cards.length,
      initialIndex: widget.start,
      child: Scaffold(
        appBar: AppBar(
          title: title,
          actions: const [TopBarEnd()],
          bottom: const TabBar(
            labelPadding: EdgeInsets.symmetric(horizontal: 4),
            tabs: [
              Tab(text: 'Hall of Fame'),
              Tab(text: 'Team Rankings'),
              Tab(text: 'Leaderboards'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            for (final card in cards)
              PageWidth(child: _Refreshable(padding: 16, builder: card)),
          ],
        ),
      ),
    );
  }
}

/// Loads its cards again when pulled down, and keeps them (and what was
/// picked in them) while another one is on screen.
class _Refreshable extends StatefulWidget {
  const _Refreshable({required this.padding, required this.builder});
  final double padding;
  final Widget Function(int refreshCount) builder;

  @override
  State<_Refreshable> createState() => _RefreshableState();
}

class _RefreshableState extends State<_Refreshable>
    with AutomaticKeepAliveClientMixin {
  int _refreshCount = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      onRefresh: () async => setState(() => _refreshCount++),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(widget.padding),
        children: [widget.builder(_refreshCount)],
      ),
    );
  }
}
