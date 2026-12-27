import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../calendar_event.dart';
import '../config.dart';
import '../export/export.dart';
import '../models.dart';
import 'common.dart';

/// The ways an event can go into someone's own calendar.
enum CalendarChoice {
  google('Google Calendar', Icons.calendar_month),

  /// iPhone and iPad: a link that opens "Add to Calendar".
  apple('Apple Calendar', Icons.phone_iphone),

  /// Computers: a file for Outlook, Apple Calendar and others.
  file('Outlook or Apple Calendar (file)', Icons.download);

  const CalendarChoice(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The choices for this device. Android gets Google Calendar only, which
/// is the one its phones open. [appleReady] is whether the calendar-file
/// function answers (docs/calendar-setup.md).
List<CalendarChoice> calendarChoices({
  required TargetPlatform platform,
  required bool web,
  required bool appleReady,
}) => [
  CalendarChoice.google,
  if (platform == TargetPlatform.iOS) ...[
    if (appleReady) CalendarChoice.apple,
  ] else if (web && platform != TargetPlatform.android)
    CalendarChoice.file,
];

/// The "Add to my calendar" line on an event. With [builder], anything
/// else that adds the event when tapped.
class AddToCalendarTile extends StatefulWidget {
  const AddToCalendarTile({super.key, required this.event, this.builder});
  final ClubEvent event;
  final Widget Function(VoidCallback onTap)? builder;

  @override
  State<AddToCalendarTile> createState() => _AddToCalendarTileState();
}

class _AddToCalendarTileState extends State<AddToCalendarTile> {
  bool _appleReady = false;

  @override
  void initState() {
    super.initState();
    // Asked before the tap: iPhones only open a new page straight from a
    // tap, with no waiting in between.
    if (defaultTargetPlatform == TargetPlatform.iOS) _checkApple();
  }

  Future<void> _checkApple() async {
    try {
      final res = await db.functions.invoke('calendar-file');
      if (!mounted) return;
      setState(() => _appleReady = (res.data as Map)['ok'] == true);
    } catch (_) {}
  }

  Future<void> _open(Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open it.')),
      );
    }
  }

  Future<void> _add(CalendarChoice choice) async {
    final e = widget.event;
    switch (choice) {
      case CalendarChoice.google:
        await _open(googleCalendarLink(e));
      case CalendarChoice.apple:
        await _open(
          Uri.parse('${AppConfig.supabaseUrl}/functions/v1/calendar-file')
              .replace(queryParameters: {'ics': calendarFile(e)}),
        );
      case CalendarChoice.file:
        await saveTextFile(
          'swimhq-event.ics',
          calendarFile(e),
          'text/calendar;charset=utf-8',
        );
    }
  }

  void _tap() {
    final choices = calendarChoices(
      platform: defaultTargetPlatform,
      web: kIsWeb,
      appleReady: _appleReady,
    );
    if (choices.length == 1) {
      _add(choices.single);
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add to my calendar'),
        children: [
          for (final c in choices)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(c.icon),
              title: Text(c.label),
              onTap: () {
                Navigator.pop(context);
                _add(c);
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder?.call(_tap) ??
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.edit_calendar),
        title: const Text('Add to my calendar'),
        onTap: _tap,
      );
}
