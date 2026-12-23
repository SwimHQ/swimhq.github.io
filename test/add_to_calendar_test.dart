import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/calendar_event.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/widgets/add_to_calendar.dart';

ClubEvent event({int days = 1, int? start, int? end, String? notes}) =>
    ClubEvent(
      id: 'e1',
      title: 'Batang Pinoy, Finals; Day & Night',
      kind: 'meet',
      startDate: DateTime(2026, 12, 31),
      endDate: DateTime(2026, 12, 30 + days),
      start: start,
      end: end,
      venue: 'Rizal Memorial, Manila',
      notes: notes,
    );

void main() {
  final now = DateTime.utc(2026, 12, 23, 1, 5);

  test('Google link: all day ends the day after, across the new year', () {
    final link = googleCalendarLink(event(days: 3));
    expect(link.host, 'calendar.google.com');
    expect(link.queryParameters['dates'], '20261231/20270103');
    expect(link.queryParameters['text'], 'Batang Pinoy, Finals; Day & Night');
    expect(link.queryParameters['location'], 'Rizal Memorial, Manila');
  });

  test('one day with a time keeps its time', () {
    final e = event(start: 420, end: 1080);
    expect(
      googleCalendarLink(e).queryParameters['dates'],
      '20261231T070000/20261231T180000',
    );
    final file = calendarFile(e, now: now);
    expect(file, contains('\r\nDTSTART:20261231T070000\r\n'));
    expect(file, contains('\r\nDTEND:20261231T180000\r\n'));
  });

  test('several days with a time go in as all-day, with the start noted', () {
    final e = event(days: 2, start: 420, end: 1080);
    expect(
      googleCalendarLink(e).queryParameters['details'],
      startsWith('Starts at 7:00 AM'),
    );
    expect(
      calendarFile(e, now: now),
      contains('DTSTART;VALUE=DATE:20261231\r\nDTEND;VALUE=DATE:20270102\r\n'),
    );
  });

  test('the calendar file escapes text and keeps lines short', () {
    final file = calendarFile(
      event(notes: 'Bring:\ncap, goggles; ${'ñ' * 80}\\END:VCALENDAR'),
      now: now,
    );
    expect(file, startsWith('BEGIN:VCALENDAR\r\n'));
    expect(file, endsWith('END:VEVENT\r\nEND:VCALENDAR\r\n'));
    expect(file, contains('DTSTAMP:20261223T010500Z'));
    expect(file, contains(r'SUMMARY:Batang Pinoy\, Finals\; Day & Night'));
    final lines = file.split('\r\n');
    for (final line in lines) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
      expect(line.contains('\n'), isFalse);
    }
    final whole = file.replaceAll('\r\n ', '');
    expect(whole, contains(r'Bring:\ncap\, goggles\; '));
    expect(lines.where((l) => l == 'END:VCALENDAR').length, 1);
  });

  test('each device gets the choices that work on it', () {
    List<CalendarChoice> on(
      TargetPlatform p, {
      bool web = true,
      bool ready = true,
    }) => calendarChoices(platform: p, web: web, appleReady: ready);
    const google = CalendarChoice.google;
    expect(on(TargetPlatform.android), [google]);
    expect(on(TargetPlatform.android, web: false), [google]);
    expect(on(TargetPlatform.iOS), [google, CalendarChoice.apple]);
    expect(on(TargetPlatform.iOS, ready: false), [google]);
    expect(on(TargetPlatform.windows), [google, CalendarChoice.file]);
  });
}
