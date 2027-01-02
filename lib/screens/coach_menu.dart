import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import 'reports_sheet.dart';

/// One choice in the coach's side menu.
typedef CoachMenuItem = (IconData icon, String title, VoidCallback onTap);

/// A titled group of choices in the coach's side menu.
typedef CoachMenuSection = (String title, List<CoachMenuItem> items);

/// The menu button (three lines) in the top right of a club. Tapping it
/// slides the coach's side menu in from the right.
class CoachMenuButton extends StatelessWidget {
  const CoachMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Menu',
      icon: const Icon(Icons.menu),
      onPressed: () => Scaffold.of(context).openEndDrawer(),
    );
  }
}

/// The coach's side menu: a panel that slides in from the right and lists
/// every extra action (attendance tools, reports, rankings...), so the
/// tabs don't need rows of buttons.
///
/// About half the screen wide: never narrower than 280 (so the words fit
/// on phones) and never wider than 380 (so it stays a side panel on
/// computers).
class CoachMenuDrawer extends StatelessWidget {
  const CoachMenuDrawer({
    super.key,
    required this.clubName,
    required this.sections,
  });

  final String clubName;
  final List<CoachMenuSection> sections;

  /// How wide the menu is on a screen [screenWidth] wide.
  static double widthFor(double screenWidth) =>
      math.min(screenWidth * 0.9, (screenWidth * 0.5).clamp(280.0, 380.0));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = widthFor(MediaQuery.sizeOf(context).width);
    return Drawer(
      width: width,
      child: SafeArea(
        child: Column(
          children: [
            // Stays put while the list scrolls, so the X is always there.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      clubName,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close menu',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  for (final (title, items) in sections) ...[
                    const Divider(height: 16),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Text(
                        title,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    for (final (icon, label, onTap) in items)
                      ListTile(
                        leading: Icon(icon),
                        title: Text(label),
                        onTap: () {
                          // Close the menu first, then do the action.
                          Navigator.of(context).pop();
                          onTap();
                        },
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The report choices for the side menu, one per kind of report.
List<CoachMenuItem> reportMenuItems(BuildContext context, Membership club) => [
  for (final (key, icon, title) in reportKinds)
    (icon, title, () => openReport(context, club, key)),
];
