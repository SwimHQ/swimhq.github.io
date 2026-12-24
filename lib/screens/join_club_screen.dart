import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../widgets/common.dart';
import 'link_requests.dart';

/// Opened from a club join link (or its QR code) once signed in: the
/// person says who they are. Parents and swimmers are linked at once when
/// the birthday and last name match and their email is confirmed;
/// otherwise a coach checks first. Coaches ask the head coach.
class JoinClubScreen extends StatefulWidget {
  const JoinClubScreen({
    super.key,
    required this.token,
    required this.asSwimmer,
  });

  /// The join link's code.
  final String token;

  /// The account was made as a swimmer (suggests "I'm a swimmer").
  final bool asSwimmer;

  @override
  State<JoinClubScreen> createState() => _JoinClubScreenState();
}

class _JoinClubScreenState extends State<JoinClubScreen> {
  late final Future<Map<String, dynamic>?> _details = _load();
  bool _busy = false;

  Future<Map<String, dynamic>?> _load() async {
    final rows = await db.rpc(
      'join_link_details',
      params: {'p_token': widget.token},
    ) as List<dynamic>;
    if (rows.isEmpty) return null;
    return Map<String, dynamic>.from(rows.first as Map);
  }

  Future<void> _family(Map<String, dynamic> d, {required bool swimmer}) async {
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FindMyChildScreen(
          asSwimmer: swimmer,
          joinToken: widget.token,
          joinClub: {'club_id': d['club_id'], 'club_name': d['club_name']},
          allowParent: !swimmer,
          allowSwimmer: swimmer,
        ),
      ),
    );
    if (sent == true && mounted) Navigator.pop(context, true);
  }

  Future<void> _coach(Map<String, dynamic> d) async {
    final club = d['club_name'] as String? ?? 'the club';
    final yes = await confirm(
      context,
      title: 'Ask to join as a coach?',
      message:
          'The head coach of $club will see your name and email and '
          'approve or decline.',
      yes: 'Ask to join',
    );
    if (!yes || !mounted) return;
    setState(() => _busy = true);
    Object? answer;
    final ok = await runAction(context, () async {
      answer = await db.rpc(
        'request_coach_join',
        params: {'p_token': widget.token},
      );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    final status = answer is Map ? (answer as Map)['status'] : null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          status == 'already_sent'
              ? 'You already asked. The head coach will answer soon.'
              : 'Request sent. You will get a notification when the head '
                    'coach answers.',
        ),
      ),
    );
    Navigator.pop(context, true);
  }

  Widget _choice({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => Card(
    child: ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      enabled: !_busy,
      onTap: onTap,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Join a club'),
        actions: const [TopBarEnd()],
      ),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: _details,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = snapshot.data;
          if (snapshot.hasError || d == null) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'This join link has stopped working. Ask your coach for '
                'the new link or QR code.',
              ),
            );
          }
          final club = d['club_name'] as String? ?? 'the club';
          final school = d['school_name'] as String?;
          final choices = <Widget>[
            if (d['for_parents'] == true)
              _choice(
                icon: Icons.family_restroom,
                title: "I'm a parent",
                subtitle: 'Find your child and type their birthday.',
                onTap: () => _family(d, swimmer: false),
              ),
            if (d['for_swimmers'] == true)
              _choice(
                icon: Icons.pool,
                title: "I'm a swimmer",
                subtitle: 'Find your name and type your birthday.',
                onTap: () => _family(d, swimmer: true),
              ),
            if (d['for_coaches'] == true)
              _choice(
                icon: Icons.sports,
                title: "I'm a coach",
                subtitle: 'Ask the head coach to add you.',
                onTap: () => _coach(d),
              ),
          ];
          // Swimmer accounts see "I'm a swimmer" first.
          if (widget.asSwimmer &&
              d['for_swimmers'] == true &&
              choices.length > 1) {
            final swimmerIndex = d['for_parents'] == true ? 1 : 0;
            choices.insert(0, choices.removeAt(swimmerIndex));
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(club, style: Theme.of(context).textTheme.headlineSmall),
                  if (school != null) Text(school),
                  const SizedBox(height: 12),
                  Text(
                    d['for_parents'] == true || d['for_swimmers'] == true
                        ? 'Who are you? Pick your swimmer and type their '
                              'birthday. You are linked right away when your '
                              'last name matches theirs and your email is '
                              'confirmed. If not, a coach checks first.'
                        : 'Ask the head coach to add you as a coach.',
                  ),
                  const SizedBox(height: 12),
                  ...choices,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
