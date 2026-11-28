import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/notifications/notification_data.dart';
import 'package:swimbase/notifications/notifications_screen.dart';
import 'package:swimbase/notifications/push.dart';

void main() {
  test('timeAgo reads like people talk', () {
    final now = DateTime(2026, 11, 28, 18, 0);
    expect(timeAgo(now.subtract(const Duration(seconds: 20)), now), 'Just now');
    expect(timeAgo(now.subtract(const Duration(minutes: 5)), now), '5 min ago');
    expect(timeAgo(now.subtract(const Duration(hours: 3)), now), '3 h ago');
    expect(timeAgo(DateTime(2026, 11, 27, 9), now), 'Yesterday');
    expect(timeAgo(DateTime(2026, 11, 24, 9), now), '4 days ago');
    expect(timeAgo(DateTime(2026, 11, 2, 9), now), '2 Nov 2026');
  });

  test('a notification row is read from the database', () {
    final n = AppNotification.fromRow({
      'id': 7,
      'kind': 'session_cancelled',
      'title': 'Training cancelled',
      'body': 'Silver: Tue 1 Dec, 5:00 AM (Pool closed)',
      'created_at': '2026-11-28T10:00:00+00:00',
      'read_at': null,
    });
    expect(n.id, 7);
    expect(n.read, isFalse);
    expect(n.icon, Icons.event_busy);
  });

  test('a device subscription is read from web/push.js', () {
    final d = PushDevice.fromJson(
      '{"endpoint":"https://push.example/1","p256dh":"k","auth":"a",'
      '"userAgent":"Phone"}',
    );
    expect(d?.endpoint, 'https://push.example/1');
    expect(d?.userAgent, 'Phone');
    expect(PushDevice.fromJson(null), isNull);
    expect(PushDevice.fromJson('{"endpoint":"https://x"}'), isNull);
  });

  testWidgets('outside a browser the card says notifications can\'t show', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PushCard())),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('can\'t show notifications'), findsOneWidget);
  });
}
