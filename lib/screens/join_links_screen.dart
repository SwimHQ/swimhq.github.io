import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../settings/settings_button.dart';
import '../export/export.dart';
import '../invite/browser.dart';
import '../invite/invite_link.dart';
import '../invite/join_poster.dart';
import '../widgets/common.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _date(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

/// The message sent with Share or Copy.
String joinShareMessage({
  required String clubName,
  required String url,
  required bool coachesOnly,
}) => coachesOnly
    ? 'Join $clubName as a coach on SwimHQ: $url\n'
          'Create your account, then the head coach approves you.'
    : 'Join $clubName on SwimHQ: $url\n'
          'Create your account, pick your swimmer and type their birthday.';

/// For the head coach, a Secretary or the superadmin: the club's join
/// links. Each link (and its QR code) can be used by many people.
class JoinLinksScreen extends StatefulWidget {
  const JoinLinksScreen({
    super.key,
    required this.clubId,
    required this.clubName,
  });

  final String clubId;
  final String clubName;

  @override
  State<JoinLinksScreen> createState() => _JoinLinksScreenState();
}

class _JoinLinksScreenState extends State<JoinLinksScreen> {
  late Future<List<Map<String, dynamic>>> _links = _load();

  Future<List<Map<String, dynamic>>> _load() async => List.from(
    await db.rpc('list_join_links', params: {'p_club_id': widget.clubId})
        as List,
  );

  void _refresh() => setState(() => _links = _load());

  String _url(Map<String, dynamic> link) => joinUrl(
    Uri.base,
    link['token'] as String,
    parents: link['for_parents'] == true,
    swimmers: link['for_swimmers'] == true,
    coaches: link['for_coaches'] == true,
  );

  String _audience(Map<String, dynamic> link) => joinLinkAudience(
    parents: link['for_parents'] == true,
    swimmers: link['for_swimmers'] == true,
    coaches: link['for_coaches'] == true,
  );

  String _message(Map<String, dynamic> link) => joinShareMessage(
    clubName: widget.clubName,
    url: _url(link),
    coachesOnly:
        link['for_coaches'] == true &&
        link['for_parents'] != true &&
        link['for_swimmers'] != true,
  );

  Future<void> _make() async {
    final made = await showDialog<bool>(
      context: context,
      builder: (_) => _MakeLinkDialog(clubId: widget.clubId),
    );
    if (made == true) _refresh();
  }

  Future<void> _turnOff(Map<String, dynamic> link) async {
    final yes = await confirm(
      context,
      title: 'Turn off this link?',
      message:
          'The link and its QR code stop working right away, also on '
          'printed posters. Requests already sent stay.',
      yes: 'Turn off',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () =>
          db.rpc('turn_off_join_link', params: {'p_link_id': link['link_id']}),
      done: 'Link turned off.',
    );
    if (ok) _refresh();
  }

  Future<void> _share(Map<String, dynamic> link) async {
    final message = _message(link);
    if (await shareText(message)) return;
    // No share sheet (most computers): copy instead.
    await Clipboard.setData(ClipboardData(text: message));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Message copied. Paste it in a chat.')),
      );
    }
  }

  Future<void> _copy(Map<String, dynamic> link) async {
    await Clipboard.setData(ClipboardData(text: _url(link)));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Link copied.')));
    }
  }

  Future<void> _poster(Map<String, dynamic> link) async {
    await runAction(
      context,
      () => printHtml(
        joinPosterHtml(
          clubName: widget.clubName,
          url: _url(link),
          audience: _audience(link),
        ),
      ),
    );
  }

  Widget _linkCard(Map<String, dynamic> link) {
    final url = _url(link);
    final label = (link['label'] as String?)?.trim();
    final ends = DateTime.tryParse('${link['expires_at'] ?? ''}')?.toLocal();
    final requests = link['requests'] as int? ?? 0;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label == null || label.isEmpty ? _audience(link) : label,
              style: theme.textTheme.titleMedium,
            ),
            Text(
              [
                'For ${_audience(link).toLowerCase()}',
                ends == null ? 'Never ends' : 'Works until ${_date(ends)}',
                '$requests ${requests == 1 ? 'request' : 'requests'} so far',
              ].join('  ·  '),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Center(
              child: QrImageView(
                data: url,
                size: 200,
                backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
                semanticsLabel: 'QR code for the join link',
              ),
            ),
            const SizedBox(height: 8),
            Center(child: SelectableText(url, textAlign: TextAlign.center)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => _share(link),
                  icon: const Icon(Icons.share),
                  label: const Text('Share'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _copy(link),
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy link'),
                ),
                if (canExport)
                  OutlinedButton.icon(
                    onPressed: () => _poster(link),
                    icon: const Icon(Icons.print),
                    label: const Text('Print QR poster'),
                  ),
                TextButton.icon(
                  onPressed: () => _turnOff(link),
                  icon: Icon(Icons.link_off, color: theme.colorScheme.error),
                  label: Text(
                    'Turn off',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Join links and QR codes'),
        actions: const [TopBarEnd()],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _make,
        icon: const Icon(Icons.add_link),
        label: const Text('Make a link'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _links,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ListView(
              children: [LoadState(error: snapshot.error, onRetry: _refresh)],
            );
          }
          final links = snapshot.data ?? const [];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  Text(
                    'One link (or its QR code) for many people. Share it in '
                    'your group chat or print the poster. Everyone who uses '
                    'it still needs a coach to approve them. Coaches who '
                    'join need the head coach.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  if (links.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'No working links yet. Tap "Make a link" to start.',
                      ),
                    ),
                  for (final link in links) _linkCard(link),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Who the link is for, an optional name, and how long it works.
class _MakeLinkDialog extends StatefulWidget {
  const _MakeLinkDialog({required this.clubId});
  final String clubId;

  @override
  State<_MakeLinkDialog> createState() => _MakeLinkDialogState();
}

class _MakeLinkDialogState extends State<_MakeLinkDialog> {
  final _label = TextEditingController();
  bool _parents = true;
  bool _swimmers = true;
  bool _coaches = false;

  /// Days the link works; null = never ends.
  int? _days;
  bool _busy = false;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () => db.rpc(
        'make_join_link',
        params: {
          'p_club_id': widget.clubId,
          'p_for_parents': _parents,
          'p_for_swimmers': _swimmers,
          'p_for_coaches': _coaches,
          'p_days': _days,
          'p_label': _label.text.trim(),
        },
      ),
      done: 'Link made.',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final someone = _parents || _swimmers || _coaches;
    return AlertDialog(
      title: const Text('Make a join link'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Who can use it?'),
            CheckboxListTile(
              value: _parents,
              onChanged: (v) => setState(() => _parents = v ?? false),
              title: const Text('Parents'),
              contentPadding: EdgeInsets.zero,
            ),
            CheckboxListTile(
              value: _swimmers,
              onChanged: (v) => setState(() => _swimmers = v ?? false),
              title: const Text('Swimmers'),
              subtitle: const Text(
                '13 and older. Younger swimmers get '
                'their login from a parent.',
              ),
              contentPadding: EdgeInsets.zero,
            ),
            CheckboxListTile(
              value: _coaches,
              onChanged: (v) => setState(() => _coaches = v ?? false),
              title: const Text('Coaches'),
              subtitle: const Text('Only the head coach can approve them.'),
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _label,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: 'Name (optional)',
                hintText: 'e.g. Families 2027',
              ),
            ),
            DropdownButtonFormField<int?>(
              initialValue: _days,
              decoration: const InputDecoration(labelText: 'Works for'),
              items: const [
                DropdownMenuItem(
                  value: null,
                  child: Text('Until I turn it off'),
                ),
                DropdownMenuItem(value: 7, child: Text('7 days')),
                DropdownMenuItem(value: 30, child: Text('30 days')),
                DropdownMenuItem(value: 90, child: Text('90 days')),
                DropdownMenuItem(value: 365, child: Text('1 year')),
              ],
              onChanged: (v) => setState(() => _days = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy || !someone ? null : _make,
          child: const Text('Make link'),
        ),
      ],
    );
  }
}
