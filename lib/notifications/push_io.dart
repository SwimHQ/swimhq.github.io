// getToken/deleteToken: see the note on fcmPrefix below.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';

/// The phone app: notifications come through Firebase Cloud Messaging
/// (FCM). The phone's FCM address is saved like a web push device, with
/// an address starting with [fcmPrefix], so the database needs no change;
/// the send-push function sees the prefix and sends it through FCM.
///
/// Only Android for now (iPhones need an Apple developer account).
///
/// It uses FCM registration tokens (getToken), which the FCM HTTP v1 send
/// API takes. The newer register()/onRegistered gives installation IDs
/// instead, which send-push doesn't use.
const fcmPrefix = 'https://fcm.googleapis.com/fcm/send/';

/// Last known permission: 'granted', 'default', 'denied' or
/// 'unsupported'. Updated by [current], [turnOn] and [listen].
String _status = 'unsupported';

bool get _supported => Platform.isAndroid && AppConfig.hasFirebase;

Future<FirebaseMessaging?> _messaging() async {
  if (!_supported) return null;
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: AppConfig.firebaseApiKey,
        appId: AppConfig.firebaseAppId,
        messagingSenderId: AppConfig.firebaseSenderId,
        projectId: AppConfig.firebaseProjectId,
      ),
    );
  }
  return FirebaseMessaging.instance;
}

Future<void> _refreshStatus(FirebaseMessaging m) async {
  final settings = await m.getNotificationSettings();
  _status = switch (settings.authorizationStatus) {
    AuthorizationStatus.authorized ||
    AuthorizationStatus.provisional => 'granted',
    AuthorizationStatus.notDetermined => 'default',
    _ => 'denied',
  };
}

String status() => _status;

/// Remembers that notifications were turned off here. Without it, asking
/// for the token again would quietly turn them back on.
const _offKey = 'push_off';

Future<bool> _isOff() async =>
    (await SharedPreferences.getInstance()).getBool(_offKey) ?? false;

Future<void> _setOff(bool off) async =>
    (await SharedPreferences.getInstance()).setBool(_offKey, off);

String _device(String token) => jsonEncode({
  'endpoint': '$fcmPrefix$token',
  // Web push needs these two; FCM doesn't, so they just say "fcm".
  'p256dh': 'fcm',
  'auth': 'fcm',
  'userAgent': 'SwimHQ Android app',
});

Future<String?> current() async {
  try {
    final m = await _messaging();
    if (m == null) return null;
    await _refreshStatus(m);
    if (_status != 'granted' || await _isOff()) return null;
    final token = await m.getToken();
    return token == null ? null : _device(token);
  } catch (_) {
    return null;
  }
}

/// [publicKey] is the web push key; the phone app doesn't need it.
Future<String?> turnOn(String publicKey) async {
  final m = await _messaging();
  if (m == null) return null;
  await m.requestPermission();
  await _refreshStatus(m);
  if (_status != 'granted') return null;
  await _setOff(false);
  final token = await m.getToken();
  return token == null ? null : _device(token);
}

Future<String?> turnOff() async {
  final m = await _messaging();
  if (m == null) return null;
  final token = await m.getToken();
  await _setOff(true);
  await m.deleteToken();
  return token == null ? null : '$fcmPrefix$token';
}

StreamSubscription<RemoteMessage>? _sub;

void listen(void Function() onMessage) {
  unawaited(() async {
    try {
      final m = await _messaging();
      if (m == null) return;
      await _refreshStatus(m);
      await _sub?.cancel();
      // While SwimHQ is open, Android doesn't show the notification, so
      // the bell refreshes instead.
      _sub = FirebaseMessaging.onMessage.listen((_) => onMessage());
    } catch (_) {}
  }());
}
