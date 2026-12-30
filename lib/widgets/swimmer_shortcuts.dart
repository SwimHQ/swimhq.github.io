import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../models.dart';
import '../screens/race_pace_screen.dart';
import '../screens/warm_up_screen.dart';
import '../warm_up.dart';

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
                () => _open(context, LoadRacePaceScreen(swimmer: swimmer)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _button(
                context,
                Icons.directions_run,
                // A hyphen that never splits "warm-up" over two lines.
                'Pre-swim warm\u2011up',
                () => _openWarmUp(context),
              ),
            ),
          ],
        ),
      );

  static void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  /// Opens the club's warm-up, or a pop-up when there is none yet.
  Future<void> _openWarmUp(BuildContext context) async {
    WarmUp? warmUp;
    var failed = false;
    try {
      warmUp = await loadClubWarmUp(clubId);
    } catch (_) {
      failed = true; // The page itself has "Try again".
    }
    if (!context.mounted) return;
    if (warmUp != null || failed) {
      _open(
        context,
        WarmUpScreen(clubId: clubId, clubName: clubName, loaded: warmUp),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.directions_run),
        title: const Text(noWarmUpTitle, textAlign: TextAlign.center),
        content: const Text(noWarmUpText, textAlign: TextAlign.center),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// An icon above its label; does [onTap].
  Widget _button(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      side: BorderSide(color: BrandPalette.of(context).fieldBorder),
      iconColor: Theme.of(context).colorScheme.primary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BrandRadius.lg),
      ),
    ),
    onPressed: onTap,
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
