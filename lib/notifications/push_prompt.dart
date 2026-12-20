import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'push.dart';
import 'push_setup.dart';

/// How long "Not now" keeps the question away.
const pushPromptSnooze = Duration(days: 7);

/// Where "Not now" is remembered (the account's user metadata).
const pushPromptSnoozeKey = 'push_prompt_snoozed_until';

/// Whether to ask about notifications after logging in: only when this
/// device can still say yes (or is an iPhone that must add SwimHQ to the
/// Home Screen first), and "Not now" wasn't tapped in the last week.
bool shouldAskForPush(
  PushStatus status,
  Map<String, dynamic>? metadata, {
  DateTime? now,
}) {
  if (status != PushStatus.notAsked && status != PushStatus.iosHomeScreen) {
    return false;
  }
  final until = DateTime.tryParse('${metadata?[pushPromptSnoozeKey] ?? ''}');
  return until == null || !until.isAfter(now ?? DateTime.now());
}

/// After logging in: asks once to turn on notifications on this device.
/// Never fails loudly.
Future<void> askForPushIfNeeded(BuildContext context) async {
  final auth = Supabase.instance.client.auth;
  final status = pushStatus();
  if (!shouldAskForPush(status, auth.currentUser?.userMetadata)) return;
  // Fetched before the dialog: iPhones only ask for permission when the
  // question comes straight from the tap, with no waiting first.
  String? key;
  if (status == PushStatus.notAsked) {
    key = await loadPushPublicKey();
    if (key == null) return; // notifications aren't set up on Supabase
  }
  if (!context.mounted) return;
  final answered = await showDialog<bool>(
    context: context,
    builder: (_) => PushPromptDialog(publicKey: key),
  );
  if (answered == true) return;
  try {
    await auth.updateUser(
      UserAttributes(
        data: {
          pushPromptSnoozeKey: DateTime.now()
              .add(pushPromptSnooze)
              .toUtc()
              .toIso8601String(),
        },
      ),
    );
  } catch (_) {
    // Asked again next time; harmless.
  }
}

/// "Turn on notifications?" with Not now / Turn on. On an iPhone that
/// hasn't added SwimHQ to the Home Screen ([publicKey] is null), it
/// explains how to do that instead.
class PushPromptDialog extends StatefulWidget {
  const PushPromptDialog({super.key, this.publicKey});
  final String? publicKey;

  @override
  State<PushPromptDialog> createState() => _PushPromptDialogState();
}

class _PushPromptDialogState extends State<PushPromptDialog> {
  bool _busy = false;

  Future<void> _turnOn(String key) async {
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final device = await turnOnPush(key);
      if (device != null) {
        await saveThisDevice(device);
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Notifications are on for this device.'),
          ),
        );
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not turn on notifications. You can try again from the '
            'bell at the top.',
          ),
        ),
      );
    }
    // Answered either way: the browser or phone remembers a "no".
    if (mounted) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.publicKey;
    if (key == null) {
      return AlertDialog(
        icon: const Icon(Icons.ios_share),
        title: const Text('Get notifications on your iPhone'),
        content: const Text(
          'To get notifications for new results, events and training '
          'changes: tap Share, then "Add to Home Screen". Open SwimHQ from '
          'the new icon and turn on notifications from the bell.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('OK'),
          ),
        ],
      );
    }
    return AlertDialog(
      icon: const Icon(Icons.notifications_active_outlined),
      title: const Text('Turn on notifications?'),
      content: const Text(
        'Get a notification on this device for new results, upcoming '
        'events, training changes and club news.',
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: _busy ? null : () => _turnOn(key),
          child: const Text('Turn on'),
        ),
      ],
    );
  }
}
