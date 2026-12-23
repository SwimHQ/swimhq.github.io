import 'package:material_ui/material_ui.dart';

import '../club_schools.dart';
import '../settings/settings_button.dart';
import '../logic.dart';
import '../widgets/common.dart';

/// The clubs a school-wide post goes to: all of them when none are picked.
List<String> targetClubs(List<String> all, Set<String> picked) => picked.isEmpty
    ? all
    : [
        for (final c in all)
          if (picked.contains(c)) c,
      ];

/// School-wide announcements (to everyone in the clubs, with a phone
/// notification) and school events (added to every club's calendar).
class SchoolNewsScreen extends StatefulWidget {
  const SchoolNewsScreen({
    super.key,
    required this.schoolId,
    required this.schoolName,
  });
  final String schoolId;
  final String schoolName;

  @override
  State<SchoolNewsScreen> createState() => _SchoolNewsScreenState();
}

class _News {
  _News(this.clubs, this.sent);
  final List<Map<String, dynamic>> clubs;
  final List<Map<String, dynamic>> sent;
}

class _SchoolNewsScreenState extends State<SchoolNewsScreen> {
  late Future<_News> _news = _load();

  Future<_News> _load() async {
    final results = await Future.wait([
      loadSchoolClubs(widget.schoolId),
      db
          .from('school_announcements')
          .select('id, title, body, club_ids, sent_to, created_at')
          .eq('school_id', widget.schoolId)
          .order('created_at', ascending: false)
          .limit(50),
    ]);
    return _News(
      List<Map<String, dynamic>>.from(results[0]),
      List<Map<String, dynamic>>.from(results[1]),
    );
  }

  void _reload() => setState(() => _news = _load());

  /// Chips to pick clubs; none picked = every club.
  Widget _clubPicker(
    List<Map<String, dynamic>> clubs,
    Set<String> picked,
    void Function(void Function()) setInner,
  ) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final c in clubs)
          FilterChip(
            label: Text(c['name'] as String? ?? ''),
            selected: picked.contains(c['id']),
            onSelected: (on) => setInner(
              () => on ? picked.add(c['id']) : picked.remove(c['id']),
            ),
          ),
      ],
    );
  }

  Future<void> _announce(List<Map<String, dynamic>> clubs) async {
    final title = TextEditingController();
    final body = TextEditingController();
    final picked = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => AlertDialog(
          title: const Text('New announcement'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: title,
                  autofocus: true,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                TextField(
                  controller: body,
                  maxLines: 5,
                  maxLength: 2000,
                  decoration: const InputDecoration(labelText: 'Message'),
                ),
                const SizedBox(height: 8),
                Text(
                  picked.isEmpty
                      ? 'Goes to everyone in every club. Tap clubs to '
                            'send to some only.'
                      : 'Goes to everyone in the picked clubs.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                _clubPicker(clubs, picked, setInner),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Send'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    int? count;
    final sent = await runAction(context, () async {
      final r = await db.rpc(
        'post_school_announcement',
        params: {
          'p_school_id': widget.schoolId,
          'p_title': title.text.trim(),
          'p_body': body.text.trim(),
          'p_club_ids': picked.toList(),
        },
      );
      count = (r as num?)?.toInt();
    });
    if (sent && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Sent to ${count ?? 0} people.')));
      _reload();
    }
  }

  Future<void> _addEvent(List<Map<String, dynamic>> clubs) async {
    final title = TextEditingController();
    final venue = TextEditingController();
    final notes = TextEditingController();
    final picked = <String>{};
    var kind = 'meet';
    DateTime? start;
    DateTime? end;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) {
          Future<void> pick(bool isEnd) async {
            final now = DateTime.now();
            final d = await showDatePicker(
              context: context,
              initialDate: (isEnd ? end ?? start : start) ?? now,
              firstDate: DateTime(now.year - 1),
              lastDate: DateTime(now.year + 2),
            );
            if (d != null) setInner(() => isEnd ? end = d : start = d);
          }

          return AlertDialog(
            title: const Text('New school event'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: title,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Title'),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'meet', label: Text('Meet')),
                      ButtonSegment(value: 'social', label: Text('Social')),
                      ButtonSegment(value: 'other', label: Text('Other')),
                    ],
                    selected: {kind},
                    onSelectionChanged: (v) => setInner(() => kind = v.first),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => pick(false),
                        child: Text(
                          start == null ? 'Pick the date' : dbDate(start!),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => pick(true),
                        child: Text(
                          end == null ? 'Last day (optional)' : dbDate(end!),
                        ),
                      ),
                    ],
                  ),
                  TextField(
                    controller: venue,
                    decoration: const InputDecoration(labelText: 'Venue'),
                  ),
                  TextField(
                    controller: notes,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    picked.isEmpty
                        ? 'Added to every club\'s calendar. Tap clubs to '
                              'add it to some only.'
                        : 'Added to the picked clubs\' calendars.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  _clubPicker(clubs, picked, setInner),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (title.text.trim().isEmpty || start == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Type a title and pick the date.')),
      );
      return;
    }
    final last = end != null && end!.isAfter(start!) ? end! : start!;
    final targets = targetClubs([
      for (final c in clubs) c['id'] as String,
    ], picked);
    final added = await runAction(context, () async {
      for (final clubId in targets) {
        await db.rpc(
          'save_event',
          params: {
            'p_event_id': null,
            'p_club_id': clubId,
            'p_title': title.text.trim(),
            'p_kind': kind,
            'p_start_date': dbDate(start!),
            'p_end_date': dbDate(last),
            'p_venue': venue.text.trim().isEmpty ? null : venue.text.trim(),
            'p_notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
            'p_group_ids': <String>[],
          },
        );
      }
    }, done: 'Event added to ${targets.length} club calendar(s).');
    if (added) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: Text('${widget.schoolName}: news and events'),
      ),
      body: FutureBuilder<_News>(
        future: _news,
        builder: (context, snapshot) {
          final news = snapshot.data;
          if (news == null) {
            return LoadState(error: snapshot.error, onRetry: _reload);
          }
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: news.clubs.isEmpty
                          ? null
                          : () => _announce(news.clubs),
                      icon: const Icon(Icons.campaign),
                      label: const Text('New announcement'),
                    ),
                    OutlinedButton.icon(
                      // Only calendars of clubs this school runs.
                      onPressed: clubsRunBySchool(news.clubs).isEmpty
                          ? null
                          : () => _addEvent(clubsRunBySchool(news.clubs)),
                      icon: const Icon(Icons.event),
                      label: const Text('New school event'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Sent announcements',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (news.sent.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Nothing sent yet.'),
                  ),
                for (final a in news.sent)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.campaign_outlined),
                      title: Text(a['title'] as String? ?? ''),
                      subtitle: Text(
                        [
                          if ((a['body'] as String? ?? '').isNotEmpty)
                            a['body'] as String,
                          '${(a['created_at'] as String? ?? '').split('T').first}'
                              '  ·  sent to ${a['sent_to'] ?? 0} people',
                        ].join('\n'),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
