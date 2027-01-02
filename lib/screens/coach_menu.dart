import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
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
  const CoachMenuButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Menu',
      icon: const Icon(Icons.menu),
      onPressed: onPressed,
    );
  }
}

/// Opens and closes the coach's side menu.
///
/// Every opening is a brand new panel on top of the screen, like a dialog,
/// so nothing is left over from the last time. (It used to be the
/// Scaffold's own drawer, which a coach saw stop opening after a while.)
class CoachMenu {
  _CoachMenuRoute? _route;

  bool get isOpen => _route?.isActive ?? false;

  /// The panel on the screen, or null while it is closed.
  Element? get panel =>
      isOpen ? _route!.panelKey.currentContext as Element? : null;

  /// Slides the menu in, unless it is open already. The tutorial keeps the
  /// keyboard for itself ([takeFocus] false).
  void open(
    BuildContext context, {
    required String clubName,
    required List<CoachMenuSection> sections,
    bool takeFocus = true,
  }) {
    if (isOpen) return;
    final route = _CoachMenuRoute(
      panel: CoachMenuDrawer(clubName: clubName, sections: sections),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      requestFocus: takeFocus,
    );
    _route = route;
    Navigator.of(context).push(route);
  }

  void close() {
    final route = _route;
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      route.navigator!.pop();
    } else {
      route.navigator!.removeRoute(route);
    }
  }
}

/// Phones and tablets: swiping works there, as it does for other menus.
bool get _swipes => switch (defaultTargetPlatform) {
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => true,
  _ => false,
};

class _CoachMenuRoute extends PopupRoute<void> {
  _CoachMenuRoute({
    required this.panel,
    required this.barrierLabel,
    super.requestFocus,
  });
  final Widget panel;
  final panelKey = GlobalKey();

  @override
  final String barrierLabel;
  @override
  Color get barrierColor => Colors.black54;
  @override
  bool get barrierDismissible => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 250);

  void _drag(DragUpdateDetails d) {
    final width = panelKey.currentContext?.size?.width;
    if (isCurrent && width != null) {
      controller!.value -= d.primaryDelta! / width;
    }
  }

  void _dragEnd(DragEndDetails d) {
    if (!isCurrent) return;
    final speed = d.primaryVelocity ?? 0;
    if (speed.abs() > 365 ? speed > 0 : controller!.value < 0.5) {
      navigator!.pop();
    } else {
      controller!.forward();
    }
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Align(
    alignment: Alignment.centerRight,
    child: GestureDetector(
      onHorizontalDragUpdate: _swipes ? _drag : null,
      onHorizontalDragEnd: _swipes ? _dragEnd : null,
      excludeFromSemantics: true,
      child: KeyedSubtree(key: panelKey, child: panel),
    ),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    position: animation.drive(
      Tween(begin: const Offset(1, 0), end: Offset.zero),
    ),
    child: child,
  );
}

/// Lets a swipe from the right edge of a phone open the side menu.
class CoachMenuEdge extends StatelessWidget {
  const CoachMenuEdge({super.key, required this.onOpen, required this.child});
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      if (_swipes)
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: 20 + MediaQuery.paddingOf(context).right,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            excludeFromSemantics: true,
            onHorizontalDragUpdate: (d) {
              if (d.primaryDelta! < 0) onOpen();
            },
          ),
        ),
    ],
  );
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(left: Radius.circular(16)),
      ),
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
                    onPressed: () {
                      if (ModalRoute.of(context)!.isCurrent) {
                        Navigator.of(context).pop();
                      }
                    },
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
                        style: ListTileStyle.drawer,
                        leading: Icon(icon),
                        title: Text(label),
                        onTap: () {
                          // A second click while the menu slides away.
                          if (!ModalRoute.of(context)!.isCurrent) return;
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
