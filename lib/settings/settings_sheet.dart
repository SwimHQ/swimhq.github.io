import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../notifications/notifications_screen.dart';
import '../widgets/common.dart' show PreviewMode, db;
import '../widgets/my_profile_card.dart';
import 'app_settings.dart';
import 'sign_out.dart';

/// Opens Settings from the bottom of the screen.
Future<void> showSettings(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (_) => const SettingsSheet(),
);

/// Settings: your own details, dark mode and notifications for this
/// device, then Sign out and Delete my account. The same for coaches,
/// parents and swimmers.
class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key});

  /// The account part needs someone signed in. It is left out of the app
  /// owner's "View as" preview, where it would show their own account.
  bool get _hasAccount =>
      AppConfig.isConfigured &&
      !PreviewMode.active &&
      db.auth.currentUser != null;

  Future<void> _signOut(BuildContext context) async {
    // Close Settings and the club first: only the sign-in screen stays.
    Navigator.of(context).popUntil((r) => r.isFirst);
    await signOutHere();
  }

  @override
  Widget build(BuildContext context) {
    final account = _hasAccount;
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
            if (account)
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: MyProfileCard(showLinks: false),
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
                'Dark mode and notifications are only for this device.',
                style: text.bodySmall,
              ),
            ),
            if (account) ...[
              const Divider(height: 24),
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Sign out'),
                onTap: () => _signOut(context),
              ),
              const AccountLinks(),
            ],
          ],
        ),
      ),
    );
  }
}
