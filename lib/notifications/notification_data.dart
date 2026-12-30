import 'package:material_ui/material_ui.dart';

/// One notification in the bell's list.
class AppNotification {
  AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.read,
  });

  factory AppNotification.fromRow(Map<String, dynamic> r) => AppNotification(
    id: (r['id'] as num).toInt(),
    kind: r['kind'] as String? ?? '',
    title: r['title'] as String? ?? '',
    body: r['body'] as String? ?? '',
    createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
    read: r['read_at'] != null,
  );

  static const columns = 'id, kind, title, body, created_at, read_at';

  final int id;
  final String kind;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;

  /// The picture next to it in the list.
  IconData get icon => switch (kind) {
    'results' => Icons.emoji_events_outlined,
    'event' => Icons.event,
    'announcement' => Icons.campaign_outlined,
    'link_request' => Icons.person_add_alt,
    'link_answer' => Icons.link,
    'dues' => Icons.payments_outlined,
    'attendance_reminder' => Icons.fact_check_outlined,
    'session_cancelled' || 'absence' => Icons.event_busy,
    'session_added' => Icons.add_circle_outline,
    'schedule_changed' => Icons.edit_calendar_outlined,
    'high_five' => Icons.celebration_outlined,
    'playday' => Icons.sports_score,
    'session_restored' => Icons.event_available,
    _ => Icons.notifications_outlined,
  };
}
