import 'dart:convert';

import 'logic.dart';
import 'models.dart';

String _day(DateTime d) => dbDate(d).replaceAll('-', '');

String _time(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}'
    '${(minutes % 60).toString().padLeft(2, '0')}00';

/// A one-day event with a time goes in at that time. A meet over several
/// days goes in as all-day, so it doesn't block the nights in between.
bool _timed(ClubEvent e) =>
    e.start != null && e.end != null && e.startDate == e.endDate;

/// The day after [d]: calendars leave the end day of an all-day event out.
DateTime _next(DateTime d) => DateTime(d.year, d.month, d.day + 1);

String _details(ClubEvent e) {
  final notes = e.notes ?? '';
  return [
    if (!e.allDay && !_timed(e)) 'Starts at ${formatTime(e.start!)}',
    if (e.course != null) courseLabel(e.course!),
    // Long notes would make the link too long to open.
    if (notes.isNotEmpty)
      notes.length > 800 ? '${notes.substring(0, 800)}...' : notes,
    ?e.link,
  ].join('\n');
}

/// Opens Google Calendar with [e] filled in, ready to save.
Uri googleCalendarLink(ClubEvent e) {
  final details = _details(e);
  return Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': e.title,
    // No time zone: the event is at the pool's time, like on the phone.
    'dates': _timed(e)
        ? '${_day(e.startDate)}T${_time(e.start!)}'
              '/${_day(e.endDate)}T${_time(e.end!)}'
        : '${_day(e.startDate)}/${_day(_next(e.endDate))}',
    if (e.venue != null) 'location': e.venue!,
    if (details.isNotEmpty) 'details': details,
  });
}

/// [e] as a calendar file (.ics) for Apple Calendar, Outlook and others.
/// Adding it again after a change updates the same entry.
String calendarFile(ClubEvent e, {DateTime? now}) {
  final stamp = (now ?? DateTime.now()).toUtc();
  final details = _details(e);
  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//SwimHQ//Events//EN',
    'METHOD:PUBLISH',
    'BEGIN:VEVENT',
    'UID:${e.id}@swimhq.github.io',
    'DTSTAMP:${_day(stamp)}T${_time(stamp.hour * 60 + stamp.minute)}Z',
    if (_timed(e)) ...[
      'DTSTART:${_day(e.startDate)}T${_time(e.start!)}',
      'DTEND:${_day(e.endDate)}T${_time(e.end!)}',
    ] else ...[
      'DTSTART;VALUE=DATE:${_day(e.startDate)}',
      'DTEND;VALUE=DATE:${_day(_next(e.endDate))}',
    ],
    'SUMMARY:${_escape(e.title)}',
    if (e.venue != null) 'LOCATION:${_escape(e.venue!)}',
    if (details.isNotEmpty) 'DESCRIPTION:${_escape(details)}',
    'END:VEVENT',
    'END:VCALENDAR',
  ].map((line) => '${_fold(line)}\r\n').join();
}

String _escape(String s) => s
    .replaceAll('\\', '\\\\')
    .replaceAll(';', '\\;')
    .replaceAll(',', '\\,')
    .replaceAll(RegExp(r'\r\n|\r|\n'), '\\n');

/// Calendar files allow 75 bytes on a line; longer ones carry on on the
/// next line after a space.
String _fold(String line) {
  final out = StringBuffer();
  var used = 0;
  for (final rune in line.runes) {
    final c = String.fromCharCode(rune);
    final size = utf8.encode(c).length;
    if (used + size > 75) {
      out.write('\r\n ');
      used = 1;
    }
    out.write(c);
    used += size;
  }
  return out.toString();
}
