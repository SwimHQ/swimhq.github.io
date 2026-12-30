import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../models.dart';
import '../screens/race_pace_screen.dart';
import '../screens/warm_up_screen.dart';

/// Two buttons side by side on a swimmer's own Home tab: their race pace
/// and the pre-swim warm-up. Parents don't get these.
class SwimmerShortcuts extends StatelessWidget {
  const SwimmerShortcuts({
    super.key,
    required this.swimmer,
    required this.clubId,
    required this.clubName,
  });
  final Swimmer swimmer;
  final String clubId;
  final String clubName;

  @override
  Widget build(BuildContext context) =>
      // Both as tall as the taller one, if a label needs two lines.
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _button(
                context,
                Icons.speed,
                'Race pace',
                LoadRacePaceScreen(swimmer: swimmer),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _button(
                context,
                Icons.directions_run,
                // A hyphen that never splits "warm-up" over two lines.
                'Pre-swim warm\u2011up',
                WarmUpScreen(clubId: clubId, clubName: clubName),
              ),
            ),
          ],
        ),
      );

  /// An icon above its label; opens [page].
  Widget _button(
    BuildContext context,
    IconData icon,
    String label,
    Widget page,
  ) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      side: BorderSide(color: BrandPalette.of(context).fieldBorder),
      iconColor: Theme.of(context).colorScheme.primary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BrandRadius.lg),
      ),
    ),
    onPressed: () =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => page)),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 26),
        const SizedBox(height: 4),
        Text(label, textAlign: TextAlign.center),
      ],
    ),
  );
}
