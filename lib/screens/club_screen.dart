import 'package:material_ui/material_ui.dart';

import '../club_logo/club_logo.dart';
import '../models.dart';
import '../notifications/notification_bell.dart';
import '../widgets/common.dart';
import 'club_tab.dart';
import 'events_tab.dart';
import 'groups_screen.dart';
import 'times_tab.dart';
import 'today_tab.dart';

/// A coach's view of one club, with Team Dashboard, Training Groups, Team
/// Calendar, Meet Results and Club Management tabs at the bottom.
class ClubScreen extends StatefulWidget {
  const ClubScreen({super.key, required this.club});
  final Membership club;

  @override
  State<ClubScreen> createState() => _ClubScreenState();
}

class _ClubScreenState extends State<ClubScreen> {
  int _tab = 0;

  // Shows the club's logo in the top right while the club is open.
  @override
  void initState() {
    super.initState();
    ClubLogos.enter(widget.club.clubId);
  }

  @override
  void dispose() {
    ClubLogos.leave(widget.club.clubId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final club = widget.club;
    return Scaffold(
      appBar: AppBar(
        title: Text(club.clubName),
        actions: const [NotificationBell(), ClubLogoBadge()],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          TodayTab(club: club),
          PageWidth(child: GroupsScreen(club: club)),
          EventsTab(club: club),
          TimesTab(club: club),
          PageWidth(
            child: ClubTab(
              club: club,
              // After a head coach handover, go back to the home screen so
              // the club opens again with the new permissions.
              onRoleChanged: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
      bottomNavigationBar: CoachTabBar(
        selectedIndex: _tab,
        onSelected: (i) => setState(() => _tab = i),
      ),
    );
  }
}

/// The five coach tabs at the bottom of a club.
///
/// Each label is two words, so it sits on two short lines. That keeps all
/// five tabs readable side by side on narrow phones.
class CoachTabBar extends StatelessWidget {
  const CoachTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _tabs = [
    (Icons.today, 'Team\nDashboard'),
    (Icons.groups, 'Training\nGroups'),
    (Icons.event, 'Team\nCalendar'),
    (Icons.timer, 'Meet\nResults'),
    (Icons.badge, 'Club\nManagement'),
  ];

  @override
  Widget build(BuildContext context) {
    // On very small phones (under 360 wide) shrink the text a little so
    // "Management" still fits on one line.
    final narrow = MediaQuery.sizeOf(context).width < 360;
    // Keeps the app's bar style (white, blue for the selected tab) and
    // only makes it taller with smaller two-line labels.
    return NavigationBarTheme(
      data: NavigationBarTheme.of(context).copyWith(
        height: 88,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => Theme.of(context).textTheme.labelSmall?.copyWith(
            height: 1.15,
            letterSpacing: 0,
            fontSize: narrow ? 10 : null,
            color: states.contains(WidgetState.selected)
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
          ),
        ),
      ),
      child: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelected,
        destinations: [
          for (final (icon, label) in _tabs)
            // Centre the two-line labels under their icons.
            DefaultTextStyle.merge(
              textAlign: TextAlign.center,
              child: NavigationDestination(icon: Icon(icon), label: label),
            ),
        ],
      ),
    );
  }
}
