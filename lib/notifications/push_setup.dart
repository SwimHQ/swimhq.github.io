import 'package:material_ui/material_ui.dart';

import '../widgets/common.dart';
import 'push.dart';

/// Goes up by one each time a notification arrives while SwimHQ is open,
/// so every bell can refresh.
final pushArrived = ValueNotifier<int>(0);

bool _listening = false;

/// Starts listening for notifications that arrive while SwimHQ is open.
void startListeningForPushes() {
  if (_listening) return;
  _listening = true;
  listenForPushes(() => pushArrived.value++);
}

/// The public push key. Empty until the send-push function has run once;
/// if so, this asks the function to make it. Null when push isn't set up
/// on Supabase yet.
Future<String?> loadPushPublicKey() async {
  try {
    final key = await db.rpc('push_public_key') as String?;
    if (key != null && key.isNotEmpty) return key;
  } catch (_) {
    return null; // the notifications update isn't on the database yet
  }
  try {
    final res = await db.functions.invoke('send-push');
    final data = res.data;
    if (data is Map && data['public_key'] is String) {
      return data['public_key'] as String;
    }
  } catch (_) {
    // The send-push function isn't on Supabase yet.
  }
  return null;
}

/// Remembers this device for the signed-in person.
Future<void> saveThisDevice(PushDevice device) => db.rpc(
  'save_push_subscription',
  params: {
    'p_endpoint': device.endpoint,
    'p_p256dh': device.p256dh,
    'p_auth': device.auth,
    'p_user_agent': device.userAgent,
  },
);

/// If notifications are on in this browser, makes sure they go to whoever
/// is signed in now. Never fails loudly.
Future<void> syncThisDevice() async {
  try {
    if (pushStatus() != PushStatus.on) return;
    final device = await currentPushDevice();
    if (device != null) await saveThisDevice(device);
  } catch (_) {}
}

/// Stops sending the signed-in person's notifications to this device
/// (used when signing out). Never fails loudly.
Future<void> forgetThisDevice() async {
  try {
    final device = await currentPushDevice();
    if (device != null) {
      await db.rpc(
        'remove_push_subscription',
        params: {'p_endpoint': device.endpoint},
      );
    }
  } catch (_) {}
}
