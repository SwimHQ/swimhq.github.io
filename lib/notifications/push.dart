import 'dart:convert';

import 'push_stub.dart' if (dart.library.js_interop) 'push_web.dart' as impl;

/// Where phone/browser notifications stand on this device.
enum PushStatus {
  /// On (permission given).
  on,

  /// Not asked yet.
  notAsked,

  /// The person said no; only the browser/phone settings can undo it.
  blocked,

  /// An iPhone or iPad: SwimHQ must be added to the Home Screen first.
  iosHomeScreen,

  /// This browser can't do notifications.
  unsupported,
}

PushStatus pushStatus() => switch (impl.status()) {
  'granted' => PushStatus.on,
  'default' => PushStatus.notAsked,
  'denied' => PushStatus.blocked,
  'ios-home-screen' => PushStatus.iosHomeScreen,
  _ => PushStatus.unsupported,
};

/// A device that said yes to notifications.
class PushDevice {
  PushDevice({
    required this.endpoint,
    required this.p256dh,
    required this.auth,
    this.userAgent,
  });

  /// Reads the JSON text that web/push.js gives back.
  static PushDevice? fromJson(String? text) {
    if (text == null || text.isEmpty) return null;
    final m = jsonDecode(text) as Map<String, dynamic>;
    final endpoint = m['endpoint'] as String?;
    final p256dh = m['p256dh'] as String?;
    final auth = m['auth'] as String?;
    if (endpoint == null || p256dh == null || auth == null) return null;
    return PushDevice(
      endpoint: endpoint,
      p256dh: p256dh,
      auth: auth,
      userAgent: m['userAgent'] as String?,
    );
  }

  final String endpoint;
  final String p256dh;
  final String auth;
  final String? userAgent;
}

/// This device's subscription, if notifications are on here.
Future<PushDevice?> currentPushDevice() async =>
    PushDevice.fromJson(await impl.current());

/// Asks for permission and subscribes. Null when the person said no.
Future<PushDevice?> turnOnPush(String publicKey) async =>
    PushDevice.fromJson(await impl.turnOn(publicKey));

/// Unsubscribes this device. Returns its old address, or null.
Future<String?> turnOffPush() => impl.turnOff();

/// Calls [onMessage] when a notification arrives while SwimHQ is open.
void listenForPushes(void Function() onMessage) => impl.listen(onMessage);
