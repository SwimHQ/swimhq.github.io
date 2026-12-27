import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../legal.dart';
import '../logic.dart';
import '../settings/settings_button.dart';
import '../widgets/common.dart';

// "Find my child": a parent (or swimmer) picks a club and types the
// swimmer's first name, last name and birthday. When all three match, a
// request goes to a coach to approve. The club's swimmers are never
// listed. Everything is checked on the server.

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
    case 'no_match':
    case 'wrong_birthday':
      final left = map['tries_left'];
      return (
        "We couldn't find a swimmer with that name and birthday in this "
            'club. ${left == 0 ? 'You have no tries left today. Try again '
                      'tomorrow, or ask your coach for an invite link.' : 'Check the spelling and the birthday, and type the '
                      'full first name ($left ${left == 1 ? 'try' : 'tries'} '
                      'left today).'}',
        false,
      );
    case 'not_found':
      return (
        "There's no swimmer with that name on the club's list. Check the "
            'spelling, or ask your coach.',
        false,
      );
  }
  return ('Something went wrong. Please try again.', false);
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
  /// already picked, and asking to add a new swimmer is allowed.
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
  final _first = TextEditingController();
  final _last = TextEditingController();
  List<Map<String, dynamic>> _clubs = const [];
  Map<String, dynamic>? _club;
  late String _role = !widget.allowParent
      ? 'swimmer'
      : !widget.allowSwimmer
      ? 'parent'
      : widget.asSwimmer
      ? 'swimmer'
      : 'parent';

  /// Asking to add someone new to the club (join links only).
  bool _newSwimmer = false;
  String? _newGender;

  bool get _fromJoinLink => widget.joinToken != null && widget.joinClub != null;

  @override
  void initState() {
    super.initState();
    if (_fromJoinLink) _club = widget.joinClub;
  }

  DateTime? _birthday;
  bool _busy = false;

  /// Ticked [linkConsentText]. Needed to send anything.
  bool _consent = false;

  /// The last name and birthday typed didn't match (join links offer
  /// "Ask the head coach" then).
  bool _noMatch = false;
  String? _message;
  int _searchVersion = 0;

  @override
  void dispose() {
    _clubSearch.dispose();
    _first.dispose();
    _last.dispose();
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

  void _pickClub(Map<String, dynamic>? club) => setState(() {
    _club = club;
    _message = null;
    _noMatch = false;
  });

  /// A name was typed: the last answer no longer counts.
  void _nameChanged(String _) => setState(() {
    _message = null;
    _noMatch = false;
  });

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
    if (picked != null) {
      setState(() {
        _birthday = picked;
        _message = null;
      });
    }
  }

  String get _swimmerName => '${_first.text.trim()} ${_last.text.trim()}';

  bool get _nameTyped =>
      _first.text.trim().isNotEmpty && _last.text.trim().isNotEmpty;

  /// Asks the server. Before the "join by typed name" SQL is run the
  /// function isn't there yet: say so in plain words.
  Future<Object?> _ask(String function, Map<String, dynamic> params) async {
    try {
      return await db.rpc(function, params: params);
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202') rethrow;
      throw const PostgrestException(
        message: 'SwimHQ is being updated. Please try again in a few minutes.',
      );
    }
  }

  Future<void> _send() async {
    if (_club == null || !_nameTyped || _birthday == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final d = _birthday!;
    Object? answer;
    final ok = await runAction(context, () async {
      answer = await _ask('request_link_by_name', {
        'p_club_id': _club!['club_id'],
        'p_first_name': _first.text.trim(),
        'p_last_name': _last.text.trim(),
        'p_birth_date': dbDate(d),
        'p_role': _role,
        if (_fromJoinLink) 'p_token': widget.joinToken,
      });
    });
    if (ok) unawaited(recordLinkConsent());
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    final (message, sent) = linkRequestOutcome(
      answer,
      _swimmerName,
      fromJoinLink: _fromJoinLink,
    );
    if (sent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      Navigator.pop(context, true);
    } else {
      setState(() {
        _message = message;
        _noMatch = true;
      });
    }
  }

  /// Not sure of the birthday: ask the head coach to link anyway.
  Future<void> _askHeadCoach() async {
    if (!_nameTyped) return;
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
      answer = await _ask('ask_head_coach_by_name', {
        'p_token': widget.joinToken,
        'p_first_name': _first.text.trim(),
        'p_last_name': _last.text.trim(),
        'p_role': _role,
      });
    });
    if (ok) unawaited(recordLinkConsent());
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    final status = answer is Map ? (answer as Map)['status'] : null;
    if (status == 'not_found') {
      setState(() => _message = linkRequestOutcome(answer, _swimmerName).$1);
      return;
    }
    final already = status == 'already_sent';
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
    final first = _first.text.trim();
    final last = _last.text.trim();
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
    if (ok) unawaited(recordLinkConsent());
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
  Widget _roleChoice() {
    final typed = _first.text.trim();
    final name = typed.isEmpty ? 'the swimmer' : typed;
    if (!widget.allowParent || !widget.allowSwimmer) {
      return Text(_role == 'parent' ? "I am $name's parent" : 'I am $name');
    }
    return SegmentedButton<String>(
      segments: [
        ButtonSegment(value: 'parent', label: Text('Parent of $name')),
        ButtonSegment(value: 'swimmer', label: Text('I am $name')),
      ],
      selected: {_role},
      onSelectionChanged: (v) => setState(() {
        _role = v.first;
        _consent = false; // The words next to the tick box change.
      }),
    );
  }

  Widget _birthdayButton() => OutlinedButton.icon(
    onPressed: _busy ? null : _pickBirthday,
    icon: const Icon(Icons.cake_outlined),
    label: Text(_birthday == null ? 'Enter birthday' : formatDate(_birthday!)),
  );

  /// The boxes for the swimmer, and the button that sends them. With
  /// [_newSwimmer] it asks the coaches to add someone who isn't on the
  /// club's list yet.
  List<Widget> _swimmerForm(BuildContext context) => [
    if (_newSwimmer) ...[
      Card(
        child: ListTile(
          leading: const Icon(Icons.person_add_alt),
          title: const Text('New to the club'),
          subtitle: const Text(
            'Type their details. A coach checks them, then adds the '
            'swimmer to the club.',
          ),
          trailing: TextButton(
            onPressed: () => setState(() {
              _newSwimmer = false;
              _message = null;
              _noMatch = false;
            }),
            child: const Text('Back'),
          ),
        ),
      ),
      const SizedBox(height: 8),
    ],
    TextField(
      controller: _first,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(labelText: 'First name'),
      onChanged: _nameChanged,
    ),
    const SizedBox(height: 8),
    TextField(
      controller: _last,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(labelText: 'Last name'),
      onChanged: _nameChanged,
    ),
    if (_newSwimmer) ...[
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
    ],
    _step(context, "3. Swimmer's birthday"),
    _birthdayButton(),
    _step(context, '4. Who are you?'),
    _roleChoice(),
    const SizedBox(height: 12),
    CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: _consent,
      onChanged: _busy ? null : (v) => setState(() => _consent = v ?? false),
      title: Text(linkConsentText(swimmer: _role == 'swimmer')),
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        style: TextButton.styleFrom(padding: EdgeInsets.zero),
        onPressed: () => openLegalPage(privacyPolicyUrl),
        child: const Text('Read the privacy policy'),
      ),
    ),
    const SizedBox(height: 12),
    FilledButton(
      onPressed: _busy || _birthday == null || !_nameTyped || !_consent
          ? null
          : _newSwimmer
          ? _sendNew
          : _send,
      child: Text(
        _newSwimmer
            ? 'Add this swimmer'
            : _fromJoinLink
            ? 'Link me'
            : 'Send request to the coach',
      ),
    ),
  ];

  Widget _step(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  @override
  Widget build(BuildContext context) {
    final club = _club;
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
                    ? "Type the swimmer's name and birthday, the way the "
                          'club has them.'
                    : "Find your club, then type the swimmer's name and "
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
                            onPressed: () => _pickClub(null),
                            child: const Text('Change'),
                          ),
                  ),
                ),
              if (club != null) ...[
                _step(context, '2. Swimmer'),
                ..._swimmerForm(context),
              ],
              if (_message != null) ...[
                const SizedBox(height: 16),
                Text(_message!, textAlign: TextAlign.center),
              ],
              if (_fromJoinLink && !_newSwimmer) ...[
                const SizedBox(height: 12),
                if (_noMatch)
                  OutlinedButton.icon(
                    onPressed: _busy || !_consent ? null : _askHeadCoach,
                    icon: const Icon(Icons.verified_user_outlined),
                    label: const Text(
                      'Not sure of the birthday? Ask the head coach instead',
                    ),
                  ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _newSwimmer = true;
                          _message = null;
                        }),
                  icon: const Icon(Icons.person_add_alt),
                  label: const Text('New to the club? Ask to be added'),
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
