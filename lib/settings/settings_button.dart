import 'package:material_ui/material_ui.dart';

import '../club_logo/club_logo.dart';
import 'settings_sheet.dart';

/// The right end of every top bar: the Settings button, then the club's
/// logo (when it has one).
class TopBarEnd extends StatelessWidget {
  const TopBarEnd({super.key});

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisSize: MainAxisSize.min,
    children: [SettingsButton(), ClubLogoBadge()],
  );
}

/// The gear that opens [SettingsSheet].
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Settings',
    icon: const Icon(Icons.settings_outlined),
    onPressed: () => showSettings(context),
  );
}
