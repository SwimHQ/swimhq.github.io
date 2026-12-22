import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../logic.dart';
import '../widgets/common.dart';
import 'notification_data.dart';
import 'push.dart';
import 'push_setup.dart';

/// The list behind the bell: new results, events and training changes.
/// Opening it marks everything as read (new ones stay bold until you
/// leave). The card at the top turns phone notifications on or off.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late Future<List<AppNotification>> _items = _load();

  Future<List<AppNotification>> _load() async {
    final rows = await db
        .from('notifications')
        .select(AppNotification.columns)
        .order('created_at', ascending: false)
        .limit(100);
    final items = [for (final r in rows) AppNotification.fromRow(r)];
    if (items.any((n) => !n.read)) {
      try {
        await db.rpc('mark_notifications_read');
      } catch (_) {}
    }
    return items;
  }

  void _refresh() => setState(() => _items = _load());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Notifications'),
      ),
      body: RefreshIndicator(
        onRefresh: () async => _refresh(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const PushCard(),
            const SizedBox(height: 8),
            FutureBuilder<List<AppNotification>>(
              future: _items,
              builder: (context, snapshot) {
                final items = snapshot.data;
                if (items == null) {
                  return LoadState(error: snapshot.error, onRetry: _refresh);
                }
                if (items.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No notifications yet. New results, events and '
                      'training changes will show up here.',
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                return Column(
                  children: [for (final n in items) _NotificationTile(n)],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile(this.n);
  final AppNotification n;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: n.read ? null : scheme.secondaryContainer,
      child: ListTile(
        leading: Icon(n.icon, color: scheme.primary),
        title: Text(
          n.title,
          style: TextStyle(fontWeight: n.read ? null : FontWeight.bold),
        ),
        subtitle: Text('${n.body}\n${timeAgo(n.createdAt)}'),
        isThreeLine: true,
      ),
    );
  }
}

/// Turns phone/computer notifications on or off for this device.
class PushCard extends StatefulWidget {
  const PushCard({super.key, this.asSwitch = false});

  /// Shown as an on/off switch in Settings, instead of a card with a
  /// button.
  final bool asSwitch;

  @override
  State<PushCard> createState() => _PushCardState();
}

class _PushCardState extends State<PushCard> {
  PushStatus _status = pushStatus();
  bool _deviceOn = false;
  bool _loading = true;
  bool _busy = false;

  /// Fetched before the tap: iPhones only ask for permission when the
  /// question comes straight from the tap, with no waiting first.
  String? _key;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final device = await currentPushDevice().catchError((_) => null);
    final key = await loadPushPublicKey();
    if (!mounted) return;
    setState(() {
      _status = pushStatus();
      _deviceOn = device != null && _status == PushStatus.on;
      _key = key;
      _loading = false;
    });
  }

  Future<void> _turnOn() async {
    final key = _key;
    if (key == null) return;
    setState(() => _busy = true);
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
    } catch (e) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not turn on notifications. Try again.'),
        ),
      );
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _check();
  }

  Future<void> _turnOff() async {
    setState(() => _busy = true);
    await forgetThisDevice();
    try {
      await turnOffPush();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _busy = false);
    _check();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && !widget.asSwitch) return const SizedBox.shrink();
    final (icon, text, button) = switch (_status) {
      _ when _deviceOn => (
        Icons.notifications_active,
        'Notifications are on for this device.',
        TextButton(
          onPressed: _busy ? null : _turnOff,
          child: const Text('Turn off'),
        ),
      ),
      PushStatus.on || PushStatus.notAsked when _key == null => (
        Icons.notifications_paused,
        'Phone notifications are not set up yet. New ones will still '
            'show here.',
        null,
      ),
      PushStatus.on || PushStatus.notAsked => (
        Icons.notifications_none,
        'Get a notification on this device for new results, events and '
            'training changes.',
        FilledButton(
          onPressed: _busy ? null : _turnOn,
          child: const Text('Turn on'),
        ),
      ),
      PushStatus.blocked => (
        Icons.notifications_off,
        'Notifications are blocked for SwimHQ on this device. To get them, '
            'allow notifications for SwimHQ in your browser or phone '
            'settings.',
        null,
      ),
      PushStatus.iosHomeScreen => (
        Icons.ios_share,
        'On iPhone or iPad: tap Share, then "Add to Home Screen". Open '
            'SwimHQ from the new icon and come back here to turn on '
            'notifications.',
        null,
      ),
      PushStatus.unsupported => (
        Icons.notifications_off,
        'This browser can\'t show notifications. New ones will still '
            'show here.',
        null,
      ),
    };
    if (widget.asSwitch) {
      // A switch that can't be used (blocked, or an iPhone without the
      // Home Screen icon) is greyed out and says what to do.
      final canSwitch = !_loading && !_busy && button != null;
      return SwitchListTile(
        secondary: Icon(
          _deviceOn ? Icons.notifications_active : Icons.notifications_none,
        ),
        title: const Text('Notifications'),
        subtitle: Text(_loading ? 'Checking...' : text),
        value: _deviceOn,
        onChanged: canSwitch ? (on) => on ? _turnOn() : _turnOff() : null,
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            Icon(icon),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
            if (button != null) ...[const SizedBox(width: 8), button],
          ],
        ),
      ),
    );
  }
}
