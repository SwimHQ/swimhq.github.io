import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../logic.dart';
import '../models.dart';
import '../settings/settings_button.dart';
import 'add_to_calendar.dart';
import 'brand_parts.dart';
import 'common.dart';
import 'meet_files.dart';

/// One event as a list row: icon, title, when and where, with small tags.
class EventTile extends StatelessWidget {
  const EventTile({
    super.key,
    required this.event,
    required this.onTap,
    this.extra,
  });
  final ClubEvent event;
  final VoidCallback onTap;

  /// An extra line under the event, e.g. the groups it is for.
  final String? extra;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final scheme = Theme.of(context).colorScheme;
    // One short line: when, where, course, and "Updated" after a change.
    final line = [
      eventWhen(e),
      if (e.venue != null) e.venue!,
      if (e.course != null) e.course!.toUpperCase(),
      if (recentlyUpdated(e)) 'Updated',
    ].join('  ·  ');
    return ListTile(
      visualDensity: VisualDensity.compact,
      leading: Icon(switch (e.kind) {
        'meet' => Icons.emoji_events,
        'social' => Icons.celebration,
        _ => Icons.event,
      }, color: scheme.primary),
      title: Text(e.title),
      subtitle: Text(extra == null ? line : '$line\n$extra'),
      isThreeLine: extra != null,
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// Opens a web page or map in the browser.
Future<void> openWebPage(BuildContext context, Uri uri) async {
  final messenger = ScaffoldMessenger.of(context);
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok) {
    messenger.showSnackBar(const SnackBar(content: Text('Could not open it.')));
  }
}

/// The full event: date, time, place with a map link, course, notes and
/// the web link.
Future<void> showEventDetails(BuildContext context, ClubEvent e) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final text = Theme.of(context).textTheme;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.title, style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                [
                  eventKindLabel(e.kind),
                  ?e.onlyLabel,
                  if (recentlyUpdated(e)) 'Updated recently',
                ].join('  ·  '),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: Text(eventWhen(e)),
                subtitle: e.allDay ? const Text('All day') : null,
              ),
              if (e.signUpBy case final day?)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.how_to_reg),
                  title: Text(signUpByText(day)),
                ),
              if (!e.endDate.isBefore(dateOnly())) AddToCalendarTile(event: e),
              if (e.venue != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.place),
                  title: Text(e.venue!),
                  subtitle: const Text('Open in Maps'),
                  onTap: () => openWebPage(context, mapsLink(e.venue!)),
                ),
              if (e.course != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.pool),
                  title: Text(courseLabel(e.course!)),
                ),
              if (e.notes != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.notes),
                  title: Text(e.notes!),
                ),
              if (e.link != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.link),
                  title: Text(e.link!),
                  subtitle: const Text('More information'),
                  onTap: switch (e.webLink) {
                    final uri? => () => openWebPage(context, uri),
                    null => null,
                  },
                ),
              if (e.kind == 'meet') ...[
                const SizedBox(height: 8),
                MeetFilesSection(eventId: e.id, meetDate: e.startDate),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// The coming events (the next 6 months) of one swimmer, or of all of a
/// parent's children together: whole-club events and events for their
/// groups. With [limit], shows only the first few and a "See all" button.
class SwimmerEvents extends StatefulWidget {
  const SwimmerEvents({super.key, required this.swimmers, this.limit});
  final List<Swimmer> swimmers;
  final int? limit;

  @override
  State<SwimmerEvents> createState() => _SwimmerEventsState();
}

/// An event, and the first names of the children it is for. No names when
/// the list is about one child only.
typedef FamilyEvent = ({ClubEvent event, List<String> names});

/// Puts each child's events in one list, soonest first, each event once.
List<FamilyEvent> mergeEvents(List<(String, List<ClubEvent>)> byChild) {
  final events = <String, ClubEvent>{};
  final names = <String, List<String>>{};
  for (final (name, list) in byChild) {
    for (final e in list) {
      events[e.id] = e;
      (names[e.id] ??= []).add(name);
    }
  }
  final sorted = events.values.toList()
    ..sort(
      byDayThenStart((e) => e.startDate.millisecondsSinceEpoch, (e) => e.start),
    );
  return [
    for (final e in sorted)
      (event: e, names: byChild.length > 1 ? names[e.id]! : const []),
  ];
}

class _SwimmerEventsState extends State<SwimmerEvents> {
  late Future<List<FamilyEvent>> _events = _load();

  Future<List<FamilyEvent>> _load() async {
    final from = dateOnly();
    return mergeEvents(
      await Future.wait([
        for (final s in widget.swimmers)
          () async {
            final rows = await db.rpc(
              'swimmer_events',
              params: {
                'p_swimmer_id': s.id,
                'p_from': dbDate(from),
                'p_to': dbDate(from.add(const Duration(days: 183))),
              },
            );
            return (
              s.firstName,
              [
                for (final r in rows as List)
                  if (ClubEvent.fromRow(r) case final e when e.isFor(s.gender))
                    e,
              ],
            );
          }(),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<FamilyEvent>>(
      future: _events,
      builder: (context, snapshot) {
        final events = snapshot.data;
        if (events == null) {
          return LoadState(
            error: snapshot.error,
            onRetry: () => setState(() => _events = _load()),
          );
        }
        final limit = widget.limit;
        final more = limit != null && events.length > limit;
        final line = Theme.of(context).colorScheme.outlineVariant;
        final list = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (events.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No upcoming events yet.'),
              ),
            for (final (i, e)
                in events.take(limit ?? events.length).indexed) ...[
              if (i > 0) Divider(height: 1, color: line),
              FamilyEventRow(event: e.event, names: e.names),
            ],
          ],
        );
        if (limit == null) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: list,
          );
        }
        return TitledCard(
          title: 'Upcoming events',
          action: more
              ? CardLink(
                  label: 'See all (${events.length})',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(
                          actions: const [TopBarEnd()],
                          title: const Text('Upcoming events'),
                        ),
                        body: PageWidth(
                          child: ListView(
                            children: [
                              SwimmerEvents(swimmers: widget.swimmers),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : null,
          child: list,
        );
      },
    );
  }
}

/// One event for families: its first day, the title, when and where, and
/// "Add" to put it in their own calendar. Tapping it opens the details.
class FamilyEventRow extends StatelessWidget {
  const FamilyEventRow({super.key, required this.event, this.names = const []});
  final ClubEvent event;

  /// The children it is for, on a page about more than one child.
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final text = Theme.of(context).textTheme;
    final soft = text.bodyMedium!.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final details = [
      if (e.kind == 'meet') 'Meet',
      ?e.venue,
      if (e.course != null) e.course!.toUpperCase(),
      if (recentlyUpdated(e)) 'Updated',
      if (names.isNotEmpty) 'For ${andList(names)}',
    ].join('  ·  ');
    return InkWell(
      onTap: () => showEventDetails(context, e),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            DateBlock(
              day: weekdayShort(e.startDate.weekday),
              date: e.startDate.day,
              tinted: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.title, style: text.titleSmall),
                  Text(eventWhen(e), style: soft),
                  if (details.isNotEmpty) Text(details, style: soft),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AddToCalendarTile(
              event: e,
              builder: (add) => Semantics(
                container: true,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(tapHeight, tapHeight),
                  ),
                  onPressed: add,
                  icon: const Icon(Icons.edit_calendar, size: 20),
                  label: Text(
                    'Add',
                    semanticsLabel: 'Add ${e.title} to my calendar',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
