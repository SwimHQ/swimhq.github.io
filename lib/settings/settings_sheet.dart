import 'package:material_ui/material_ui.dart';

import '../notifications/notifications_screen.dart';
import 'app_settings.dart';

/// Opens Settings from the bottom of the screen.
Future<void> showSettings(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (_) => const SettingsSheet(),
);

/// Settings for this device: dark mode and notifications. The same for
/// coaches, parents and swimmers.
class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Settings', style: text.titleLarge),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: AppSettings.darkMode,
              builder: (_, on, _) => SwitchListTile(
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Dark mode'),
                value: on,
                onChanged: AppSettings.setDarkMode,
              ),
            ),
            const PushCard(asSwitch: true),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                'These settings are only for this device.',
                style: text.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
