import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';

/// The place in a ranking, in a small circle: gold for 1st, silver for
/// 2nd, bronze for 3rd, and the usual colour from 4th on. Every ranked
/// list in the app uses this, so they all look the same.
class PlaceBadge extends StatelessWidget {
  const PlaceBadge(
    this.place, {
    super.key,
    this.radius = 14,
    this.otherColour,
    this.style,
  });
  final int place;
  final double radius;

  /// The circle from 4th place on; null = the theme's usual circle.
  final Color? otherColour;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final medal = BrandColors.medal(place);
    return CircleAvatar(
      radius: radius,
      backgroundColor: medal ?? otherColour,
      // Navy reads well on all three metals, in light and dark mode.
      foregroundColor: medal == null ? null : BrandColors.navy,
      child: Text('$place', style: style),
    );
  }
}
