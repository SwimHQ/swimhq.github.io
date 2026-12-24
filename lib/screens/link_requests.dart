import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../settings/settings_button.dart';
import '../widgets/common.dart';

// "Find my child": a parent (or swimmer) picks a club, picks the
// swimmer's name and types the birthday. A right birthday sends a
// request that a coach approves. Everything is checked on the server.

/// What the request is for, in words: "Parent of Lia Santos".
String linkRequestLabel(String role, String swimmerName) => switch (role) {
  'swimmer' => 'Swimmer login for $swimmerName',
  'assistant_coach' => 'Coach',
  _ => 'Parent of $swimmerName',
};

/// What approving a request does, for the coach's "Approve?" box.
String coachApproveMessage({
  required String role,
  required String asker,
  required String swimmer,
  required bool isNew,
}) {
  final added = isNew
      ? '$swimmer will be added to the club (in Unassigned, no group yet). '
      : '';
  return switch (role) {
    'assistant_coach' =>
      'Only approve if you know $asker. They will join as an assistant '
          'coach and can take attendance, enter times and see every swimmer.',
    'swimmer' =>
      '${added}Only approve if you know this is $swimmer. They will log in '
          'as $swimmer and see the club.',
    _ =>
      '${added}Only approve if you know $asker is a parent of $swimmer. '
          "They will see $swimmer's times, attendance and events.",
  };
}

/// The small line on a waiting request: how it was checked.
String coachRequestNote(Map<String, dynamic> r) {
  if (r['role'] == 'assistant_coach') return 'Asked with a coach join link';
  if (r['birthday_unverified'] == true) {
    return "Birthday didn't match: check carefully before approving";
  }
  if (r['is_new'] != true) return 'Birthday matched';
  final born = DateTime.tryParse('${r['new_birth_date'] ?? ''}');
  final gender = switch (r['new_gender']) {
    'male' => 'Male',
    'female' => 'Female',
    _ => null,
  };
  return [
    'New swimmer, not on your list yet',
    if (born != null) 'born ${formatDate(born)}',
    ?gender,
  ].join('  ·  ');
}

/// The message to show after asking, from request_link()'s answer.
/// Returns (message, sent).
/// [fromJoinLink]: asked with the club's QR code / join link, where a
/// matching last name links at once. A coach checks a different last name
/// or an unconfirmed email first (the answer's 'reason' says which).
(String, bool) linkRequestOutcome(
  Object? answer,
  String swimmerName, {
  bool fromJoinLink = false,
}) {
  final map = answer is Map ? answer : const {};
  switch (map['status']) {
    case 'linked':
      return ('Done! You are now linked to $swimmerName.', true);
    case 'sent':
      return (
        fromJoinLink && map['reason'] == 'email'
            ? "You haven't confirmed your email yet, so a coach will check "
                  'this first. To be linked right away, tap the link in '
                  'our email, then try again.'
            : fromJoinLink && map['reason'] == 'last_name'
            ? "Your last name is different from $swimmerName's, so a "
                  'coach will check this first. You will get a '
                  'notification when they answer.'
            : 'Request sent. A coach will check it, and you will get a '
                  'notification when they answer.',
        true,
      );
    case 'already_sent':
      return (
        'You already asked to be linked to $swimmerName. A coach will '
            'answer soon.',
        true,
      );
    case 'wrong_birthday':
      final left = map['tries_left'];
      return (
        left == 0
            ? "That birthday doesn't match. You have no tries left today. "
                  'Try again tomorrow, or ask your coach for an invite link.'
            : "That birthday doesn't match. Check it and try again "
                  '($left ${left == 1 ? 'try' : 'tries'} left today).',
        false,
      );
  }
  return ('Something went wrong. Please try again.', false);
}

/// Swimmers whose name contains [search] (any order of words).
List<Map<String, dynamic>> filterSwimmerNames(
  List<Map<String, dynamic>> swimmers,
  String search,
) {
  final words = search
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return swimmers;
  return [
    for (final s in swimmers)
      if (words.every(
        (w) => '${s['first_name']} ${s['last_name']}'.toLowerCase().contains(w),
      ))
        s,
  ];
}

/// The screen where a parent or swimmer finds their club and child.
class FindMyChildScreen extends StatefulWidget {
  const FindMyChildScreen({
    super.key,
    required this.asSwimmer,
    this.joinToken,
    this.joinClub,
    this.allowParent = true,
    this.allowSwimmer = true,
  });

  /// True when the account was made by a swimmer ("Find my club").
  final bool asSwimmer;

  /// Opened from a club join link: the link's code. The club is then
  /// already picked, and "not on the list" requests are allowed.
  final String? joinToken;

  /// The join link's club: {'club_id': ..., 'club_name': ...}.
  final Map<String, dynamic>? joinClub;

  /// Which roles the join link allows.
  final bool allowParent;
  final bool allowSwimmer;

  @override
  State<FindMyChildScreen> createState() => _FindMyChildScreenState();
}

class _FindMyChildScreenState extends State<FindMyChildScreen> {
  final _clubSearch = TextEditingController();
  final _nameSearch = TextEditingController();
  List<Map<String, dynamic>> _clubs = const [];
  Map<String, dynamic>? _club;
  List<Map<String, dynamic>>? _swimmers;
  Map<String, dynamic>? _swimmer;
  late String _role = !widget.allowParent
      ? 'swimmer'
      : !widget.allowSwimmer
      ? 'parent'
      : widget.asSwimmer
      ? 'swimmer'
      : 'parent';

  /// Showing the "not on the list" form (join links only).
  bool _newSwimmer = false;
  final _newFirst = TextEditingController();
  final _newLast = TextEditingController();
  String? _newGender;

  bool get _fromJoinLink => widget.joinToken != null && widget.joinClub != null;

  @override
  void initState() {
    super.initState();
    if (_fromJoinLink) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pickClub(widget.joinClub!);
      });
    }
  }

  DateTime? _birthday;
  bool _busy = false;

  /// The last birthday typed didn't match (join links offer "Ask the
  /// head coach" then).
  bool _wrongBirthday = false;
  String? _message;
  int _searchVersion = 0;

  @override
  void dispose() {
    _clubSearch.dispose();
    _nameSearch.dispose();
    _newFirst.dispose();
    _newLast.dispose();
    super.dispose();
  }

  Future<void> _searchClubs(String text) async {
    final version = ++_searchVersion;
    if (text.trim().length < 2) {
      setState(() => _clubs = const []);
      return;
    }
    try {
      final rows = await db.rpc(
        'find_clubs_to_join',
        params: {'p_search': text.trim()},
      );
      if (!mounted || version != _searchVersion) return;
      setState(() => _clubs = List<Map<String, dynamic>>.from(rows as List));
    } catch (_) {
      // Keep the old list; the person can keep typing.
    }
  }

  Future<void> _pickClub(Map<String, dynamic> club) async {
    setState(() {
      _club = club;
      _swimmers = null;
      _swimmer = null;
      _birthday = null;
      _message = null;
    });
    try {
      final rows = await rpcAllRows(
        'club_swimmer_names',
        params: {'p_club_id': club['club_id']},
      );
      if (mounted) setState(() => _swimmers = rows);
    } catch (e) {
      if (mounted) {
        setState(() {
          _swimmers = const [];
          _message = "Couldn't load the club's swimmers. Please try again.";
        });
      }
    }
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthday ?? DateTime(now.year - 10, 1, 1),
      firstDate: DateTime(1940),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.input,
      helpText: "Swimmer's birthday",
    );
    if (picked != null) setState(() => _birthday = picked);
  }

  String get _swimmerName =>
      '${_swimmer?['first_name'] ?? ''} ${_swimmer?['last_name'] ?? ''}'.trim();

  Future<void> _send() async {
    if (_swimmer == null || _birthday == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final d = _birthday!;
    Object? answer;
    final ok = await runAction(context, () async {
      answer = await db.rpc(
        _fromJoinLink ? 'request_link_with_join' : 'request_link',
        params: {
          if (_fromJoinLink) 'p_token': widget.joinToken,
          'p_swimmer_id': _swimmer!['swimmer_id'],
          'p_birth_date': dbDate(d),
          'p_role': _role,
        },
      );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    final (message, sent) = linkRequestOutcome(
      answer,
      _swimmerName,
      fromJoinLink: _fromJoinLink,
    );
    _wrongBirthday =
        answer is Map && (answer as Map)['status'] == 'wrong_birthday';
    if (sent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      Navigator.pop(context, true);
    } else {
      setState(() => _message = message);
    }
  }

  /// The birthday didn't match: ask the head coach to link anyway.
  Future<void> _askHeadCoach() async {
    if (_swimmer == null) return;
    final yes = await confirm(
      context,
      title: 'Ask the head coach?',
      message:
          'The head coach will see your name and email and check that you '
          '${_role == 'parent' ? 'are $_swimmerName\'s parent' : 'are $_swimmerName'} '
          'before linking you.',
      yes: 'Ask the head coach',
    );
    if (!yes || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    Object? answer;
    final ok = await runAction(context, () async {
      answer = await db.rpc(
        'ask_head_coach_to_link',
        params: {
          'p_token': widget.joinToken,
          'p_swimmer_id': _swimmer!['swimmer_id'],
          'p_role': _role,
        },
      );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    final already =
        answer is Map && (answer as Map)['status'] == 'already_sent';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          already
              ? 'You already asked. The head coach will answer soon.'
              : 'Sent to the head coach. You will get a notification when '
                    'they answer.',
        ),
      ),
    );
    Navigator.pop(context, true);
  }

  /// "Not on the list": asks the coaches to add a new swimmer.
  Future<void> _sendNew() async {
    final first = _newFirst.text.trim();
    final last = _newLast.text.trim();
    if (first.isEmpty || last.isEmpty) {
      setState(() => _message = "Type the swimmer's first and last name.");
      return;
    }
    if (_newGender == null || _birthday == null) {
      setState(() => _message = 'Choose Male or Female and the birthday.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    Object? answer;
    final ok = await runAction(context, () async {
      answer = await db.rpc(
        'request_new_swimmer',
        params: {
          'p_token': widget.joinToken,
          'p_first_name': first,
          'p_last_name': last,
          'p_birth_date': dbDate(_birthday!),
          'p_gender': _newGender,
          'p_role': _role,
        },
      );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    final (message, sent) = linkRequestOutcome(
      answer,
      '$first $last',
      fromJoinLink: true,
    );
    if (sent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      Navigator.pop(context, true);
    } else {
      setState(() => _message = message);
    }
  }

  /// Parent of the swimmer, or the swimmer: only the roles the link allows.
  Widget _roleChoice(String firstName) {
    if (!widget.allowParent || !widget.allowSwimmer) {
      return Text(
        _role == 'parent' ? "I am $firstName's parent" : 'I am $firstName',
      );
    }
    return SegmentedButton<String>(
      segments: [
        ButtonSegment(value: 'parent', label: Text('Parent of $firstName')),
        ButtonSegment(value: 'swimmer', label: Text('I am $firstName')),
      ],
      selected: {_role},
      onSelectionChanged: (v) => setState(() => _role = v.first),
    );
  }

  Widget _birthdayButton() => OutlinedButton.icon(
    onPressed: _busy ? null : _pickBirthday,
    icon: const Icon(Icons.cake_outlined),
    label: Text(_birthday == null ? 'Enter birthday' : formatDate(_birthday!)),
  );

  /// The form for a swimmer who isn't on the club's list yet.
  List<Widget> _newSwimmerForm(BuildContext context) {
    final first = _newFirst.text.trim().isEmpty
        ? 'the swimmer'
        : _newFirst.text.trim();
    return [
      Card(
        child: ListTile(
          leading: const Icon(Icons.person_add_alt),
          title: const Text('Swimmer not on the list'),
          subtitle: const Text(
            'Type their details. A coach checks them, then adds the '
            'swimmer to the club.',
          ),
          trailing: TextButton(
            onPressed: () => setState(() {
              _newSwimmer = false;
              _message = null;
            }),
            child: const Text('Back to list'),
          ),
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _newFirst,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'First name'),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _newLast,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Last name'),
      ),
      const SizedBox(height: 12),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'male', label: Text('Male')),
          ButtonSegment(value: 'female', label: Text('Female')),
        ],
        selected: {?_newGender},
        emptySelectionAllowed: true,
        onSelectionChanged: (v) =>
            setState(() => _newGender = v.isEmpty ? null : v.first),
      ),
      _step(context, '3. Who are you?'),
      _roleChoice(first),
      _step(context, '4. Birthday'),
      _birthdayButton(),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _busy || _birthday == null ? null : _sendNew,
        child: const Text('Add this swimmer'),
      ),
    ];
  }

  Widget _step(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  @override
  Widget build(BuildContext context) {
    final club = _club;
    final swimmers = _swimmers;
    final shown = swimmers == null
        ? const <Map<String, dynamic>>[]
        : filterSwimmerNames(swimmers, _nameSearch.text);
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: Text(
          _fromJoinLink
              ? 'Join ${widget.joinClub!['club_name'] ?? 'the club'}'
              : widget.asSwimmer
              ? 'Find my club'
              : "Find my child's club",
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                _fromJoinLink
                    ? 'Find the swimmer, then type their birthday.'
                    : 'Find your club and the swimmer, then type their '
                          'birthday. A coach checks your request before you '
                          'can see anything.',
              ),
              _step(context, '1. Club'),
              if (club == null) ...[
                TextField(
                  controller: _clubSearch,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Type the club or school name',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: _searchClubs,
                ),
                for (final c in _clubs)
                  ListTile(
                    leading: const Icon(Icons.groups),
                    title: Text(c['club_name'] as String? ?? ''),
                    subtitle: c['school_name'] == null
                        ? null
                        : Text(c['school_name'] as String),
                    onTap: () => _pickClub(c),
                  ),
                if (_clubSearch.text.trim().length >= 2 && _clubs.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'No club found. Check the spelling, or ask your coach '
                      'for an invite link.',
                    ),
                  ),
              ] else
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.groups),
                    title: Text(club['club_name'] as String? ?? ''),
                    trailing: _fromJoinLink
                        ? null
                        : TextButton(
                            onPressed: () => setState(() {
                              _club = null;
                              _swimmers = null;
                              _swimmer = null;
                            }),
                            child: const Text('Change'),
                          ),
                  ),
                ),
              if (club != null) ...[
                _step(context, '2. Swimmer'),
                if (swimmers == null)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_newSwimmer)
                  ..._newSwimmerForm(context)
                else if (_swimmer == null) ...[
                  TextField(
                    controller: _nameSearch,
                    decoration: const InputDecoration(
                      labelText: "Type the swimmer's name",
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  for (final s in shown.take(30))
                    ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text('${s['last_name']}, ${s['first_name']}'),
                      onTap: () => setState(() {
                        _swimmer = s;
                        _message = null;
                        _wrongBirthday = false;
                      }),
                    ),
                  if (shown.length > 30)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('Type more of the name to see others.'),
                    ),
                  if (_fromJoinLink)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OutlinedButton.icon(
                        onPressed: () => setState(() {
                          _newSwimmer = true;
                          _birthday = null;
                          _message = null;
                          final words = _nameSearch.text.trim().split(
                            RegExp(r'\s+'),
                          );
                          if (_newFirst.text.isEmpty &&
                              words.first.isNotEmpty) {
                            _newFirst.text = words.first;
                            if (words.length > 1) {
                              _newLast.text = words.sublist(1).join(' ');
                            }
                          }
                        }),
                        icon: const Icon(Icons.person_add_alt),
                        label: const Text('Swimmer not on the list?'),
                      ),
                    ),
                ] else
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.person),
                      title: Text(_swimmerName),
                      trailing: TextButton(
                        onPressed: () => setState(() => _swimmer = null),
                        child: const Text('Change'),
                      ),
                    ),
                  ),
              ],
              if (_swimmer != null && !_newSwimmer) ...[
                _step(context, '3. Who are you?'),
                _roleChoice('${_swimmer!['first_name']}'),
                _step(context, "4. ${_swimmer!['first_name']}'s birthday"),
                _birthdayButton(),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _busy || _birthday == null ? null : _send,
                  child: Text(
                    _fromJoinLink ? 'Link me' : 'Send request to the coach',
                  ),
                ),
              ],
              if (_message != null) ...[
                const SizedBox(height: 16),
                Text(_message!, textAlign: TextAlign.center),
              ],
              if (_fromJoinLink &&
                  _wrongBirthday &&
                  _swimmer != null &&
                  !_newSwimmer) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _askHeadCoach,
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const Text(
                    "Not sure of the birthday? Ask the head coach instead",
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The signed-in person's own requests: waiting, approved or declined.
class MyLinkRequestsCard extends StatefulWidget {
  const MyLinkRequestsCard({super.key});

  @override
  State<MyLinkRequestsCard> createState() => _MyLinkRequestsCardState();
}

class _MyLinkRequestsCardState extends State<MyLinkRequestsCard> {
  late Future<List<Map<String, dynamic>>> _rows = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    try {
      return List<Map<String, dynamic>>.from(
        await db.rpc('my_link_requests') as List,
      );
    } catch (_) {
      // Before the update is run on the database.
      return const [];
    }
  }

  Future<void> _cancel(Map<String, dynamic> r) async {
    final ok = await runAction(
      context,
      () => db.rpc(
        'cancel_link_request',
        params: {'p_request_id': r['request_id']},
      ),
      done: 'Request cancelled.',
    );
    if (ok && mounted) setState(() => _rows = _load());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _rows,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const [];
        if (rows.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            Text(
              'Your requests',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final r in rows)
              Card(
                child: ListTile(
                  leading: Icon(switch (r['status']) {
                    'approved' => Icons.check_circle_outline,
                    'declined' => Icons.cancel_outlined,
                    _ => Icons.hourglass_empty,
                  }),
                  title: Text(
                    linkRequestLabel(
                      r['role'] as String? ?? 'parent',
                      r['swimmer_name'] as String? ?? '',
                    ),
                  ),
                  subtitle: Text(
                    '${r['club_name'] ?? ''}  ·  ${switch (r['status']) {
                      'approved' => 'Approved',
                      'declined' => 'Declined. Ask your coach for an invite link.',
                      _ => 'Waiting for a coach',
                    }}',
                  ),
                  trailing: r['status'] == 'pending'
                      ? TextButton(
                          onPressed: () => _cancel(r),
                          child: const Text('Cancel'),
                        )
                      : null,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// For coaches: families waiting to be linked, with Approve / Decline.
class CoachLinkRequestsCard extends StatefulWidget {
  const CoachLinkRequestsCard({super.key, this.onChanged});

  /// Called after a request is approved (the club list may change).
  final VoidCallback? onChanged;

  @override
  State<CoachLinkRequestsCard> createState() => _CoachLinkRequestsCardState();
}

class _CoachLinkRequestsCardState extends State<CoachLinkRequestsCard> {
  late Future<List<Map<String, dynamic>>> _rows = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    try {
      return List<Map<String, dynamic>>.from(
        await db.rpc('coach_link_requests') as List,
      );
    } catch (_) {
      // Before the update is run on the database.
      return const [];
    }
  }

  String _asker(Map<String, dynamic> r) {
    final name = (r['asker_name'] as String?)?.trim() ?? '';
    return name.isEmpty ? (r['asker_email'] as String? ?? 'Someone') : name;
  }

  Future<void> _answer(Map<String, dynamic> r, bool approve) async {
    final asker = _asker(r);
    final swimmer = r['swimmer_name'] as String? ?? '';
    final yes = await confirm(
      context,
      title: approve ? 'Approve $asker?' : 'Decline $asker?',
      message: approve
          ? coachApproveMessage(
              role: r['role'] as String? ?? 'parent',
              asker: asker,
              swimmer: swimmer,
              isNew: r['is_new'] == true,
            )
          : '$asker will be told the request was declined.',
      yes: approve ? 'Approve' : 'Decline',
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => db.rpc(
        'answer_link_request',
        params: {'p_request_id': r['request_id'], 'p_approve': approve},
      ),
      done: approve ? '$asker is now linked.' : 'Request declined.',
    );
    if (ok && mounted) {
      setState(() => _rows = _load());
      widget.onChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _rows,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const [];
        if (rows.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            Text(
              'Waiting for your approval',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final r in rows)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _asker(r),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if ((r['asker_email'] as String?)?.isNotEmpty == true)
                        Text(r['asker_email'] as String),
                      const SizedBox(height: 4),
                      Text(
                        '${linkRequestLabel(r['role'] as String? ?? 'parent', r['swimmer_name'] as String? ?? '')}'
                        '  ·  ${r['club_name'] ?? ''}',
                      ),
                      Text(
                        coachRequestNote(r),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (r['email_confirmed'] == false)
                        Text(
                          "Email not confirmed yet: make sure you know who "
                          'this is',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.error,
                              ),
                        ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => _answer(r, false),
                            child: const Text('Decline'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () => _answer(r, true),
                            child: const Text('Approve'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
