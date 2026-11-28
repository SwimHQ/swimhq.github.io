import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../widgets/common.dart';
import 'notifications_screen.dart';
import 'push_setup.dart';

/// The bell at the top of the screen, with the number of unread
/// notifications. Tapping it opens the list.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  int _unread = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    startListeningForPushes();
    pushArrived.addListener(_load);
    _load();
    syncThisDevice();
    // Checks again every minute while the app is open.
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    pushArrived.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final n = await db.rpc('unread_notifications_count') as int?;
      if (mounted) setState(() => _unread = n ?? 0);
    } catch (_) {
      // Offline, or the notifications update isn't on the database yet.
    }
  }

  Future<void> _open() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const NotificationsScreen()));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _unread == 0 ? 'Notifications' : '$_unread new notifications',
      onPressed: _open,
      icon: Badge(
        isLabelVisible: _unread > 0,
        label: Text(_unread > 99 ? '99+' : '$_unread'),
        child: Icon(
          _unread > 0 ? Icons.notifications : Icons.notifications_outlined,
        ),
      ),
    );
  }
}
