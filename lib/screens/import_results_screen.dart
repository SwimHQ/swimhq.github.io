import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../hytek.dart';
import '../import/pdf_picker.dart';
import '../logic.dart';
import '../models.dart';
import '../seasonal_import.dart';
import '../widgets/common.dart';
import 'bulk_add_swimmers.dart';
import 'check_times_screen.dart';
import 'swimmer_form.dart';

/// Lets the coach pick a Hy-Tek results PDF and reads it. Returns null
/// (after saying why) when nothing could be read.
Future<({HytekMeet meet, String fileName})?> pickHytekMeet(
  BuildContext context,
) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  if (!canReadPdfs) {
    say('Uploading results works in the web app for now.');
    return null;
  }
  PickedPdf? picked;
  try {
    picked = await pickPdfText();
  } catch (e) {
    say(
      'Could not read that PDF. Check that it opens on this device and '
      'that you are online, then try again.',
    );
    return null;
  }
  if (picked == null) return null;
  final meet = parseHytekResults(picked.text);
  // A Seasonal report needs the newest PDF reader (web/pdf_text.js); a
  // browser can still have an older copy right after an update.
  if (meet.swims.isEmpty &&
      RegExp(
        r'Seasonal\s+Spreadsheet\s+Report',
        caseSensitive: false,
      ).hasMatch(picked.text) &&
      !picked.text.contains(seasonalWordsMarker)) {
    say(
      'This browser still has an older copy of SwimHQ. Reload the page '
      '(or close and reopen the app), then upload ${picked.fileName} again.',
    );
    return null;
  }
  // Each swimmer's line in a Top Times report is read by its birthday.
  if (meet.swims.isEmpty &&
      RegExp(
        r'Individual\s+Top\s+Times',
        caseSensitive: false,
      ).hasMatch(picked.text)) {
    say(
      'No best times could be read from ${picked.fileName}. In Team Manager, '
      'make the Top Times report again with Include Birth Date ticked, in '
      'the 1 column format.',
    );
    return null;
  }
  // A Relay Top Times report has relays only, no individual swims.
  if (meet.swims.isEmpty && meet.relays.isEmpty) {
    say(
      'No swims found in ${picked.fileName}. Only Hy-Tek Meet Manager '
      'results and Team Manager Top Times (individual or relay) or '
      'Seasonal Spreadsheet PDFs can '
      'be read.',
    );
    return null;
  }
  return (meet: meet, fileName: picked.fileName);
}

/// Lets the coach pick a Hy-Tek results PDF, then opens the check screen.
/// Returns true when times were saved.
Future<bool> uploadHytekResults(BuildContext context, Membership club) async {
  final file = await pickHytekMeet(context);
  if (file == null || !context.mounted) return false;
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => ImportResultsScreen(
        club: club,
        meet: file.meet,
        fileName: file.fileName,
      ),
    ),
  );
  return saved == true;
}

/// Everything the check screen needs from the database.
class _ClubSide {
  _ClubSide(this.swimmers, this.groups, this.teamNames, this.aliases);
  final List<Swimmer> swimmers; // active
  final List<Group> groups;
  final List<String> teamNames;
  final Map<String, String> aliases; // name key -> swimmer id
}

/// One person in the results (all their swims), and what to do with them.
class _Person {
  _Person(this.key, this.swims);
  final String key;
  final List<HytekSwim> swims;
  HytekSwim get first => swims.first;

  /// The app swimmer these times go to (null = skip).
  String? swimmerId;

  /// True when the coach linked the name by hand ("Same as..."), so it
  /// is remembered for next time.
  bool linked = false;

  /// True when the coach added this person as a new swimmer.
  bool added = false;

  /// True when the app found the swimmer by itself (decides which list
  /// the person is shown in, even after the coach changes it).
  bool autoMatched = false;

  /// Ticked in step 1: this person's times are checked in step 2 and
  /// saved. Swimmers found in the app start ticked.
  bool include = false;
}

/// One of the club's relays in the results, and what to save.
class _Relay {
  _Relay(this.relay)
    : legCount = relay.legDistance > 0
          ? (relay.distance ~/ relay.legDistance).clamp(1, 8)
          : 4;
  final HytekRelay relay;
  final int legCount;
  bool include = true;

  /// Swimmers the coach picked by hand, by leg (1 = first swimmer).
  /// An empty string means "not in the app".
  final Map<int, String> picked = {};
}

/// Shows what was read from the PDF: the meet, the club's swimmers found
/// in it, and names not found (to add, link or skip). Then saves.
class ImportResultsScreen extends StatefulWidget {
  const ImportResultsScreen({
    super.key,
    required this.club,
    required this.meet,
    required this.fileName,
  });
  final Membership club;
  final HytekMeet meet;
  final String fileName;

  @override
  State<ImportResultsScreen> createState() => _ImportResultsScreenState();
}

class _ImportResultsScreenState extends State<ImportResultsScreen> {
  late final _meetName = TextEditingController(
    text: widget.meet.meetName ?? '',
  );
  late DateTime? _date = widget.meet.startDate;
  late DateTime? _endDate = widget.meet.endDate; // null = one day
  String? _course;
  late Future<_ClubSide> _side = _load();
  Set<String>? _teams; // the club's teams in this file
  List<_Person> _people = [];
  List<_Relay> _relays = [];
  bool _saving = false;

  /// 0 = teams and swimmers, 1 = swimmers and results, 2 = relays.
  int _step = 0;

  @override
  void dispose() {
    _meetName.dispose();
    super.dispose();
  }

  Future<_ClubSide> _load() async {
    final clubId = widget.club.clubId;
    final results = await Future.wait([
      db
          .from('swimmers')
          .select(swimmerColumns)
          .eq('club_id', clubId)
          .eq('status', 'active')
          .order('last_name')
          .order('first_name'),
      db.from('groups').select().eq('club_id', clubId),
      db.from('clubs').select('team_names').eq('id', clubId),
      db
          .from('swimmer_name_aliases')
          .select('name_key, swimmer_id')
          .eq('club_id', clubId),
    ]);
    final clubRows = results[2];
    final side = _ClubSide(
      [for (final r in results[0]) Swimmer.fromRow(r)]..sort(compareSwimmers),
      sortGroups([for (final r in results[1]) Group.fromRow(r)]),
      [
        if (clubRows.isNotEmpty)
          for (final t in (clubRows.first['team_names'] as List?) ?? [])
            t as String,
        // The club's full name counts too ("Xavier School Swim Club").
        if (widget.club.clubName.trim().isNotEmpty) widget.club.clubName.trim(),
      ],
      {
        for (final r in results[3])
          r['name_key'] as String: r['swimmer_id'] as String,
      },
    );
    _setUp(side);
    return side;
  }

  List<NamedSwimmer> _named(_ClubSide side) => [
    for (final s in side.swimmers)
      NamedSwimmer(s.id, s.firstName, s.lastName, s.birthDate),
  ];

  /// Picks the club's teams in the file (first time only) and sorts the
  /// swims into people.
  void _setUp(_ClubSide side) {
    final named = _named(side);
    if (_teams == null) {
      final ours = {
        for (final t in widget.meet.teams)
          if (isOurTeam(t.key, side.teamNames)) t.key,
      };
      if (ours.isEmpty) {
        // No saved team names match: take the teams where the club's
        // swimmers were found.
        for (final s in widget.meet.swims) {
          if (matchSwimmer(s, named, side.aliases) != null) ours.add(s.team);
        }
      }
      _teams = ours;
    }
    final old = {for (final p in _people) p.key: p};
    final byKey = <String, List<HytekSwim>>{};
    // DQ swims too, so a swimmer who was only disqualified can still be
    // matched (their DQs go to the Meet report only).
    for (final s in [...widget.meet.swims, ...widget.meet.dqSwims]) {
      if (!_teams!.contains(s.team)) continue;
      byKey.putIfAbsent(s.nameKey, () => []).add(s);
    }
    _people = [
      for (final e in byKey.entries)
        old[e.key] ??
            (_Person(e.key, e.value)
              ..swimmerId = matchSwimmer(e.value.first, named, side.aliases)
              ..autoMatched =
                  matchSwimmer(e.value.first, named, side.aliases) != null
              ..include =
                  matchSwimmer(e.value.first, named, side.aliases) != null),
    ]..sort((a, b) => a.first.displayName.compareTo(b.first.displayName));

    final oldRelays = {for (final r in _relays) r.relay: r};
    _relays = [
      for (final r in widget.meet.relays)
        if (_teams!.contains(r.team)) oldRelays[r] ?? _Relay(r),
    ];
  }

  /// The printed relay swimmer for [leg], if the PDF lists one.
  HytekLeg? _printedLeg(_Relay r, int leg) {
    for (final l in r.relay.legs) {
      if (l.leg == leg) return l;
    }
    return null;
  }

  /// The app swimmer for a relay leg: picked by hand, else the same as in
  /// the individual events above, else found by name.
  String? _legSwimmer(_ClubSide side, _Relay r, int leg) {
    final picked = r.picked[leg];
    if (picked != null) return picked.isEmpty ? null : picked;
    final printed = _printedLeg(r, leg);
    if (printed == null) return null;
    for (final p in _people) {
      if (p.key == printed.nameKey) return p.swimmerId;
    }
    return matchName(
      printed.firstName,
      printed.lastName,
      _named(side),
      side.aliases,
    );
  }

  Future<void> _pickLeg(_ClubSide side, _Relay r, int leg) async {
    final printed = _printedLeg(r, leg);
    final likely = printed == null
        ? const <NamedSwimmer>[]
        : likelySwimmers(printed.firstName, printed.lastName, _named(side));
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => PickSwimmerDialog(
        printedName: printed?.displayName ?? 'swimmer $leg',
        swimmers: side.swimmers,
        likelyIds: [for (final s in likely) s.id],
        allowNone: true,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => r.picked[leg] = picked);
  }

  Swimmer? _swimmer(_ClubSide side, String? id) {
    for (final s in side.swimmers) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Picks the meet's days: tap the first day and the last day (tap the
  /// same day twice for a one-day meet).
  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = _date ?? today;
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: start, end: _endDate ?? start),
      firstDate: DateTime(now.year - 30),
      lastDate: today,
      helpText: 'Days of the meet',
      saveText: 'Done',
    );
    if (picked == null) return;
    setState(() {
      _date = picked.start;
      _endDate = picked.end.isAfter(picked.start) ? picked.end : null;
    });
  }

  Future<void> _addSwimmer(_ClubSide side, _Person p) async {
    final s = p.first;
    final form = await showSwimmerForm(
      context,
      groups: side.groups,
      firstName: s.firstName,
      lastName: s.lastName,
      gender: s.gender,
      birthDate: s.birthDate,
      note:
          'From the results: ${s.displayName}, ${s.team}'
          '${s.age == null ? '' : ', age ${s.age}${_topTimes ? '' : ' at the meet'}'}.',
    );
    if (form == null || !mounted) return;
    // Same name and birthday = the swimmer already in the club.
    for (final x in side.swimmers) {
      if (nameKeyOf(x.firstName, x.lastName) ==
              nameKeyOf(form.firstName, form.lastName) &&
          dbDate(x.birthDate) == dbDate(form.birthDate)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '${x.fullName} is already in the club, so these times go '
                'to them.',
              ),
            ),
          );
        setState(() {
          p.swimmerId = x.id;
          p.linked = true;
          p.added = false;
        });
        return;
      }
    }
    String? id;
    final ok = await runAction(context, () async {
      final row = await db
          .from('swimmers')
          .insert({
            'club_id': widget.club.clubId,
            'first_name': form.firstName,
            'last_name': form.lastName,
            'birth_date': dbDate(form.birthDate),
            'gender': form.gender,
            if (form.nickname != null) 'nickname': form.nickname,
            'current_group_id': form.groupId,
          })
          .select(swimmerColumns)
          .single();
      side.swimmers.add(Swimmer.fromRow(row));
      id = row['id'] as String;
    }, done: '${form.firstName} ${form.lastName} added to the club.');
    if (ok && mounted) {
      setState(() {
        p.swimmerId = id;
        p.added = true;
        p.linked = false;
      });
    }
  }

  Future<void> _sameAs(_ClubSide side, _Person p) async {
    final named = _named(side);
    final likely = likelySwimmers(p.first.firstName, p.first.lastName, named);
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => PickSwimmerDialog(
        printedName: p.first.displayName,
        swimmers: side.swimmers,
        likelyIds: [for (final s in likely) s.id],
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      p.swimmerId = picked;
      p.linked = true;
      p.added = false;
    });
  }

  /// Unticks the person (step 1 can tick them again).
  void _skip(_Person p) => setState(() => p.include = false);

  /// Names not found yet (in events or relays), once each.
  /// [people]: the ticked swimmers from step 1; [relays]: swimmers in the
  /// ticked relays.
  List<NewSwimmerCandidate> _candidates(
    _ClubSide side, {
    bool people = true,
    bool relays = true,
  }) {
    final seen = <String>{};
    final list = <NewSwimmerCandidate>[];
    for (final p in _people) {
      if (!people || !p.include) continue;
      if (p.swimmerId != null || !seen.add(p.key)) continue;
      final s = p.first;
      list.add(
        NewSwimmerCandidate(
          key: p.key,
          firstName: s.firstName,
          lastName: s.lastName,
          gender: s.gender,
          age: s.age,
          team: s.team,
          birthDate: s.birthDate,
        ),
      );
    }
    final keys = {for (final p in _people) p.key};
    for (final r in _relays.where((r) => relays && r.include)) {
      for (final l in r.relay.legs) {
        if (keys.contains(l.nameKey) || !seen.add(l.nameKey)) continue;
        if (_legSwimmer(side, r, l.leg) != null) continue;
        if (r.picked[l.leg] == '') continue; // marked "not in the app"
        list.add(
          NewSwimmerCandidate(
            key: l.nameKey,
            firstName: l.firstName,
            lastName: l.lastName,
            gender: r.relay.gender == 'mixed' ? null : r.relay.gender,
            age: l.age,
            team: r.relay.team,
          ),
        );
      }
    }
    return list;
  }

  Future<void> _addAll(
    _ClubSide side, {
    bool people = true,
    bool relays = true,
  }) async {
    final added = await addSwimmersFromResults(
      context,
      club: widget.club,
      candidates: _candidates(side, people: people, relays: relays),
      groups: side.groups,
      // A Top Times report prints each swimmer's age today.
      meetDate: _topTimes ? DateTime.now() : _date,
      existing: side.swimmers,
    );
    if (added.isEmpty || !mounted) return;
    setState(() {
      final have = {for (final x in side.swimmers) x.id};
      for (final x in added.values) {
        if (have.add(x.id)) side.swimmers.add(x);
      }
      for (final p in _people) {
        final s = added[p.key];
        if (s == null) continue;
        p.swimmerId = s.id;
        p.added = true;
        p.linked = false;
      }
      for (final r in _relays) {
        for (final l in r.relay.legs) {
          final s = added[l.nameKey];
          if (s != null) r.picked[l.leg] = s.id;
        }
      }
    });
  }

  String _courseOf(HytekSwim s) => s.course ?? _course ?? '';

  /// A Top Times report: every time has its own meet and date.
  bool get _topTimes => widget.meet.isTopTimes;

  /// What's missing from the meet details (step 1), if anything.
  String? _meetProblem() {
    if (_topTimes) return null;
    if (_meetName.text.trim().isEmpty) return 'Type the meet name.';
    if (_date == null) return 'Pick the date of the meet.';
    if (widget.meet.needsCourse && _course == null) {
      return 'Pick long course or short course.';
    }
    return null;
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  /// The ticked swimmers that have an app swimmer to save times to.
  List<_Person> get _chosen =>
      _people.where((p) => p.include && p.swimmerId != null).toList();

  Future<void> _save(_ClubSide side) async {
    final chosen = _chosen;
    final relays = _relays.where((r) => r.include).toList();
    final problem =
        _meetProblem() ??
        (chosen.isEmpty && relays.isEmpty
            ? 'There are no swimmers to save times for.'
            : null);
    if (problem != null) {
      if (_meetProblem() != null) setState(() => _step = 0);
      _say(problem);
      return;
    }
    final rows = [
      for (final p in chosen)
        for (final s in p.swims)
          if (!s.dq)
            {
              'swimmer_id': p.swimmerId,
              'course': _courseOf(s),
              'stroke': s.stroke,
              'distance': s.distance,
              'time_cs': s.timeCs,
              if (s.meetName != null) 'meet_name': s.meetName,
              if (s.date != null) 'swim_date': dbDate(s.date!),
            },
    ];
    // For a Top Times report the upload is listed under the report's
    // name, from the oldest to the newest swim saved.
    var from = _date;
    var to = _endDate;
    if (_topTimes) {
      from = null;
      to = null;
      final dates = [
        for (final p in chosen)
          for (final s in p.swims) s.date!,
        for (final r in relays)
          if (r.relay.date != null) r.relay.date!,
      ];
      for (final d in dates) {
        if (from == null || d.isBefore(from)) from = d;
        if (to == null || d.isAfter(to)) to = d;
      }
      if (to == from) to = null;
    }
    final aliases = [
      for (final p in chosen)
        if (p.linked) {'name_key': p.key, 'swimmer_id': p.swimmerId},
      // Relay swimmers the coach linked by hand are remembered too.
      for (final r in relays)
        for (final e in r.picked.entries)
          if (e.value.isNotEmpty && _printedLeg(r, e.key) != null)
            {'name_key': _printedLeg(r, e.key)!.nameKey, 'swimmer_id': e.value},
    ];
    final relayRows = [
      for (final r in relays)
        {
          'course': r.relay.course ?? _course,
          'stroke': r.relay.stroke,
          'distance': r.relay.distance,
          'leg_distance': r.relay.legDistance,
          'gender': r.relay.gender,
          'age_group': r.relay.ageGroup,
          'relay_letter': r.relay.letter,
          'time_cs': r.relay.timeCs,
          // A Relay Top Times report: each relay's own meet and date.
          if (r.relay.meetName != null) 'meet_name': r.relay.meetName,
          if (r.relay.date != null) 'swim_date': dbDate(r.relay.date!),
          'legs': [
            for (var leg = 1; leg <= r.legCount; leg++)
              if (_printedLeg(r, leg) != null ||
                  _legSwimmer(side, r, leg) != null)
                {
                  'leg': leg,
                  'swimmer_id': _legSwimmer(side, r, leg),
                  'name':
                      _printedLeg(r, leg)?.displayName ??
                      _swimmer(side, _legSwimmer(side, r, leg))?.fullName ??
                      '?',
                  'age': _printedLeg(r, leg)?.age,
                },
          ],
        },
    ];
    setState(() => _saving = true);
    Map<String, dynamic>? result;
    // For the Meet report: places read from the PDF and how many were
    // saved, so the coach can tell when they didn't go in.
    var placesFound = 0;
    int? placesSaved;
    String? placesError;
    _seedError = null;
    int? dqSaved;
    String? dqError;
    final ok = await runAction(context, () async {
      if (widget.meet.isSeasonal) {
        result = await _importSeasonal(rows, aliases);
        return;
      }
      final r = await db.rpc(
        'import_swim_results',
        params: {
          'p_club_id': widget.club.clubId,
          'p_meet_name': _topTimes
              ? widget.meet.meetName
              : _meetName.text.trim(),
          'p_swim_date': dbDate(from!),
          'p_rows': rows,
          'p_aliases': aliases,
          'p_file_name': widget.fileName,
          'p_relays': relayRows,
          'p_end_date': to == null ? null : dbDate(to),
        },
      );
      result = Map<String, dynamic>.from(r as Map);
      // The seed times printed in the PDF, for Most improved. Also fills
      // them for times saved before. A failure here doesn't undo the
      // upload: those times then score 0 until the PDF is uploaded again,
      // and the dialog below says so.
      final seeds = [
        for (final p in chosen)
          for (final s in p.swims)
            if (!s.dq && s.seedCs != null && s.meetName == null)
              {
                'swimmer_id': p.swimmerId,
                'course': _courseOf(s),
                'stroke': s.stroke,
                'distance': s.distance,
                'time_cs': s.timeCs,
                'seed_cs': s.seedCs,
              },
      ];
      if (seeds.isNotEmpty && !_topTimes) {
        try {
          await db.rpc(
            'set_seed_times',
            params: {
              'p_club_id': widget.club.clubId,
              'p_swim_date': dbDate(from!),
              'p_end_date': to == null ? null : dbDate(to),
              'p_rows': seeds,
            },
          );
        } catch (e) {
          _seedError = '$e';
        }
      }
      // The places and age groups printed in the PDF, for the Meet report
      // (medals, the Rank column, "Women 11-12 100 Breast"). A failure
      // doesn't undo the upload; the dialog below says so.
      final places = [
        for (final p in chosen)
          for (final s in p.swims)
            if (!s.dq &&
                (s.place != null || s.eventGroup != null) &&
                s.meetName == null)
              {
                'swimmer_id': p.swimmerId,
                'course': _courseOf(s),
                'stroke': s.stroke,
                'distance': s.distance,
                'time_cs': s.timeCs,
                'place': s.place,
                'division': s.division,
                'event_group': s.eventGroup,
              },
      ];
      if (places.isNotEmpty && !_topTimes) {
        placesFound = places.where((r) => r['place'] != null).length;
        try {
          placesSaved = await db.rpc(
            'set_result_places',
            params: {
              'p_club_id': widget.club.clubId,
              'p_swim_date': dbDate(from!),
              'p_end_date': to == null ? null : dbDate(to),
              'p_rows': places,
            },
          ) as int?;
        } catch (e) {
          placesError = '$e';
        }
      }
      // Disqualified swims, for the Meet report only ("DQ" as the rank).
      // Nothing is worked out from them. A failure doesn't undo the upload.
      final dqs = [
        for (final p in chosen)
          for (final s in p.swims)
            if (s.dq && s.meetName == null)
              {
                'swimmer_id': p.swimmerId,
                'course': _courseOf(s),
                'stroke': s.stroke,
                'distance': s.distance,
                'seed_cs': s.seedCs,
                'event_group': s.eventGroup,
              },
      ];
      if (dqs.isNotEmpty && !_topTimes) {
        try {
          dqSaved = await db.rpc(
            'save_dq_swims',
            params: {
              'p_club_id': widget.club.clubId,
              'p_import_id': result!['import_id'],
              'p_meet_name': _meetName.text.trim(),
              'p_swim_date': dbDate(from!),
              'p_end_date': to == null ? null : dbDate(to),
              'p_rows': dqs,
            },
          ) as int?;
        } catch (e) {
          dqError = '$e';
        }
      }
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok || result == null) return;
    final added = result!['added'] as int? ?? 0;
    // Times from this upload that look wrong next to the swimmers' other
    // times (see Check times).
    final importIds = {
      if (result!['import_id'] != null) result!['import_id'] as String,
      // A Seasonal report: one upload per meet.
      ...?(result!['import_ids'] as List<String>?),
    };
    final lookWrong = added == 0
        ? 0
        : await countUploadIssues(widget.club.clubId, importIds, [
            for (final p in chosen) p.swimmerId!,
          ]);
    if (!mounted) return;
    final pbs = result!['new_pbs'] as int? ?? 0;
    final dupes = result!['already_saved'] as int? ?? 0;
    final skipped = result!['skipped'] as int? ?? 0;
    final relaysAdded = result!['relays_added'] as int? ?? 0;
    final relayDupes = result!['relays_already_saved'] as int? ?? 0;
    final check = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          added + relaysAdded == 0 ? 'Nothing new to save' : 'Results saved',
        ),
        content: Text(
          [
            '$added ${added == 1 ? 'time' : 'times'} saved'
                '${widget.meet.isSeasonal && _seasonalMeets > 0 ? ' from $_seasonalMeets ${_seasonalMeets == 1 ? 'meet' : 'meets'}' : ''}'
                '${pbs > 0 ? ', including $pbs new PB${pbs == 1 ? '' : 's'}' : ''}.',
            if (dupes > 0)
              '$dupes ${dupes == 1 ? 'was' : 'were'} already saved, so '
                  '${dupes == 1 ? 'it was' : 'they were'} left as they are.',
            if (relaysAdded > 0)
              '$relaysAdded ${relaysAdded == 1 ? 'relay' : 'relays'} saved.',
            if (relayDupes > 0)
              '$relayDupes ${relayDupes == 1 ? 'relay was' : 'relays were'} '
                  'already saved.',
            if (skipped > 0)
              '$skipped not kept (events the app doesn\'t track, like '
                  '100 IM long course, or a date before the swimmer was born '
                  'or in the future).',
            if (_seedError != null)
              'Seed times couldn\'t be saved, so some of these swims score 0 '
                  'for Most improved. Upload the same PDF again to fill '
                  'them in: $_seedError',
            if (placesError != null)
              'Places (1st, 2nd...) couldn\'t be saved for the Meet report: '
                  '$placesError',
            if (placesError == null && placesFound > 0 && placesSaved != null)
              'Places read for $placesFound swims'
                  '${placesSaved! > 0 ? '; $placesSaved updated' : ' (already saved)'}.',
            if (placesFound == 0 && !_topTimes)
              'No places (1st, 2nd...) were found in this file.',
            if (dqSaved != null && dqSaved! > 0)
              '$dqSaved DQ ${dqSaved == 1 ? 'swim' : 'swims'} saved for the '
                  'Meet report (shown with DQ as the rank).',
            if (dqError != null)
              'DQ swims couldn\'t be saved for the Meet report: $dqError',
            if (lookWrong > 0)
              '$lookWrong ${lookWrong == 1 ? 'time looks' : 'times look'} '
                  'wrong next to the swimmers\' other times. Tap Check times '
                  'to look at ${lookWrong == 1 ? 'it' : 'them'} (also in the '
                  'menu).',
            if (added + relaysAdded > 0)
              'If something looks wrong, you can undo this upload from '
                  'the Meet Results tab.',
          ].join('\n\n'),
        ),
        actions: [
          if (lookWrong > 0)
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Check times'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    final nav = Navigator.of(context);
    nav.pop(added + relaysAdded > 0);
    if (check == true) {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => CheckTimesScreen(club: widget.club),
        ),
      );
    }
  }

  /// A Seasonal Spreadsheet Report holds many meets. Each meet is saved
  /// as its own upload, so it shows in Recent uploads and the Meet report
  /// like a meet whose results PDF was uploaded, and can be undone on its
  /// own. A meet already in the app (same days, alike name, e.g. cut short
  /// in the report) keeps its saved name and days, so the Meet report
  /// finds every swimmer's time in one place. Then every new time with no
  /// seed gets the swimmer's best from before that meet as its seed, for
  /// Most improved points.
  Future<Map<String, dynamic>> _importSeasonal(
    List<Map<String, dynamic>> rows,
    List<Map<String, dynamic>> aliases,
  ) async {
    final clubId = widget.club.clubId;
    final dates = [
      for (final r in rows) DateTime.parse(r['swim_date'] as String),
    ]..sort();
    final saved = [
      for (final r in await selectAllRows(
        () => db
            .from('result_imports')
            .select('meet_name, swim_date, end_date')
            .eq('club_id', clubId)
            .gte(
              'swim_date',
              dbDate(dates.first.subtract(const Duration(days: 40))),
            )
            .lte('swim_date', dbDate(dates.last.add(const Duration(days: 1))))
            .order('swim_date'),
      ))
        SavedMeet(
          r['meet_name'] as String? ?? '',
          DateTime.parse(r['swim_date'] as String),
          r['end_date'] == null
              ? null
              : DateTime.parse(r['end_date'] as String),
        ),
    ];

    // The rows of each meet, under the name and days it is saved with.
    final groups =
        <String, ({SavedMeet meet, List<Map<String, dynamic>> rows})>{};
    for (final r in rows) {
      final name = r['meet_name'] as String;
      final date = DateTime.parse(r['swim_date'] as String);
      final meet =
          findSavedMeet(name, date, saved) ?? SavedMeet(name, date, null);
      final key = '${meet.name}|${dbDate(meet.start)}';
      final g = groups.putIfAbsent(key, () => (meet: meet, rows: []));
      g.rows.add({...r, 'meet_name': meet.name});
    }

    var added = 0, pbs = 0, dupes = 0, skipped = 0, meets = 0;
    final importIds = <String>[]; // the meets that got new times
    var first = true;
    for (final g in groups.values) {
      final r = Map<String, dynamic>.from(
        await db.rpc(
          'import_swim_results',
          params: {
            'p_club_id': clubId,
            'p_meet_name': g.meet.name,
            'p_swim_date': dbDate(g.meet.start),
            'p_rows': g.rows,
            'p_aliases': first ? aliases : const [],
            'p_file_name': widget.fileName,
            'p_relays': const [],
            'p_end_date': g.meet.end == null ? null : dbDate(g.meet.end!),
          },
        ) as Map,
      );
      first = false;
      final n = r['added'] as int? ?? 0;
      added += n;
      pbs += r['new_pbs'] as int? ?? 0;
      dupes += r['already_saved'] as int? ?? 0;
      skipped += r['skipped'] as int? ?? 0;
      if (n > 0) {
        meets++;
        if (r['import_id'] != null) importIds.add(r['import_id'] as String);
      } else if (r['import_id'] != null) {
        // Nothing new from this meet: don't leave an empty upload behind.
        try {
          await db.rpc(
            'undo_result_import',
            params: {'p_import_id': r['import_id']},
          );
        } catch (_) {}
      }
    }

    // Seeds for Most improved: the best time from before each meet. Also
    // when no time was new: uploading the report again fills in seeds that
    // couldn't be saved the first time.
    final swimmerIds = {for (final r in rows) r['swimmer_id'] as String};
    if (swimmerIds.isNotEmpty) {
      try {
        final ids = swimmerIds.toList();
        final all = [
          // A few at a time keeps the web address short enough.
          for (var i = 0; i < ids.length; i += 150)
            for (final r in await selectAllRows(
              () => db
                  .from('swim_results')
                  .select(
                    'id, swimmer_id, course, stroke, distance, time_cs, '
                    'swim_date, meet_name, seed_cs',
                  )
                  .eq('club_id', clubId)
                  .inFilter('swimmer_id', ids.skip(i).take(150).toList())
                  .order('id'),
            ))
              (
                rec: TimeOnRecord(
                  id: r['id'] as String,
                  swimmerId: r['swimmer_id'] as String,
                  course: r['course'] as String,
                  stroke: r['stroke'] as String,
                  distance: r['distance'] as int,
                  timeCs: r['time_cs'] as int,
                  date: DateTime.parse(r['swim_date'] as String),
                  seedCs: r['seed_cs'] as int?,
                ),
                meet: r['meet_name'] as String? ?? '',
              ),
        ];
        final records = [for (final a in all) a.rec];
        for (final g in groups.values) {
          final from = g.meet.start;
          final to = g.meet.end ?? g.meet.start;
          final targets = [
            for (final a in all)
              if (a.meet == g.meet.name &&
                  !a.rec.date.isBefore(from) &&
                  !a.rec.date.isAfter(to))
                a.rec,
          ];
          final seeds = bestsBeforeMeet(
            targets: targets,
            all: records,
            meetStart: from,
          );
          if (seeds.isEmpty) continue;
          await db.rpc(
            'set_seed_times',
            params: {
              'p_club_id': clubId,
              'p_swim_date': dbDate(from),
              'p_end_date': g.meet.end == null ? null : dbDate(g.meet.end!),
              'p_rows': [
                for (final t in targets)
                  if (seeds[t.id] != null)
                    {
                      'swimmer_id': t.swimmerId,
                      'course': t.course,
                      'stroke': t.stroke,
                      'distance': t.distance,
                      'time_cs': t.timeCs,
                      'seed_cs': seeds[t.id],
                    },
              ],
            },
          );
        }
      } catch (e) {
        // The times are saved; they just score 0 for Most improved, and
        // the dialog says so.
        _seedError = '$e';
      }
    }
    _seasonalMeets = meets;
    return {
      'import_ids': importIds,
      'added': added,
      'new_pbs': pbs,
      'already_saved': dupes,
      'skipped': skipped,
      'relays_added': 0,
      'relays_already_saved': 0,
    };
  }

  /// How many meets of a seasonal report got new times (for the dialog).
  int _seasonalMeets = 0;

  /// Why the seed times of the last upload couldn't be saved, if they
  /// couldn't (for the dialog).
  String? _seedError;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: const [TopBarEnd()],
        title: const Text('Check the results'),
      ),
      body: FutureBuilder<_ClubSide>(
        future: _side,
        builder: (context, snapshot) {
          final side = snapshot.data;
          if (side == null) {
            return LoadState(
              error: snapshot.error,
              onRetry: () => setState(() => _side = _load()),
            );
          }
          return _body(context, side);
        },
      ),
    );
  }

  Widget _body(BuildContext context, _ClubSide side) {
    final count = _chosen.fold<int>(
      0,
      (n, p) => n + p.swims.where((s) => !s.dq).length,
    );
    final relayCount = _relays.where((r) => r.include).length;
    final saveLabel = [
      if (count > 0) '$count ${count == 1 ? 'time' : 'times'}',
      if (relayCount > 0) '$relayCount ${relayCount == 1 ? 'relay' : 'relays'}',
    ].join(' and ');
    final ticked = _people.where((p) => p.include).length;
    final page = switch (_step) {
      0 => _stepTeams(context, side),
      1 => _stepResults(context, side),
      _ => _stepRelays(context, side),
    };
    final Widget next = switch (_step) {
      0 => FilledButton.icon(
        onPressed: () {
          final problem = _meetProblem();
          if (problem != null) return _say(problem);
          setState(() => _step = 1);
        },
        icon: const Icon(Icons.arrow_forward),
        label: Text(
          'Next: check $ticked ${ticked == 1 ? 'swimmer' : 'swimmers'}',
        ),
      ),
      1 => FilledButton.icon(
        onPressed: () => setState(() => _step = 2),
        icon: const Icon(Icons.arrow_forward),
        label: Text('Next: relays (${_relays.length})'),
      ),
      _ => FilledButton.icon(
        onPressed: _saving || saveLabel.isEmpty ? null : () => _save(side),
        icon: _saving
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.save_alt),
        label: Text(
          saveLabel.isEmpty ? 'No times to save yet' : 'Save $saveLabel',
        ),
      ),
    };
    return Column(
      children: [
        _stepBar(context),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            key: ValueKey(_step), // start each step at the top
            padding: const EdgeInsets.only(bottom: 24),
            children: page,
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                if (_step > 0) ...[
                  OutlinedButton.icon(
                    onPressed: _saving
                        ? null
                        : () => setState(() => _step -= 1),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Back'),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(child: next),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// "1 Teams & swimmers  2 Results  3 Relays": the current step is
  /// filled in; earlier steps can be tapped to go back.
  Widget _stepBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const names = ['Teams & swimmers', 'Results', 'Relays'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          for (var i = 0; i < names.length; i++)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: i < _step && !_saving
                    ? () => setState(() => _step = i)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 13,
                        backgroundColor: i <= _step
                            ? scheme.primary
                            : scheme.surfaceContainerHighest,
                        foregroundColor: i <= _step
                            ? scheme.onPrimary
                            : scheme.onSurfaceVariant,
                        child: i < _step
                            ? const Icon(Icons.check, size: 16)
                            : Text(
                                '${i + 1}',
                                style: const TextStyle(fontSize: 13),
                              ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        names[i],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: i == _step
                              ? FontWeight.w700
                              : FontWeight.normal,
                          color: i == _step
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// "Select all" and "Deselect all" buttons.
  Widget _allButtons({
    required VoidCallback onAll,
    required VoidCallback onNone,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Wrap(
      spacing: 4,
      children: [
        TextButton.icon(
          onPressed: onAll,
          icon: const Icon(Icons.check_box_outlined, size: 18),
          label: const Text('Select all'),
        ),
        TextButton.icon(
          onPressed: onNone,
          icon: const Icon(Icons.check_box_outline_blank, size: 18),
          label: const Text('Deselect all'),
        ),
      ],
    ),
  );

  /// Step 1: the meet, the club's teams in the file, and which swimmers'
  /// times to bring in (swimmers found in the app start ticked).
  List<Widget> _stepTeams(BuildContext context, _ClubSide side) {
    final text = Theme.of(context).textTheme;
    final found = _people.where((p) => p.autoMatched).toList();
    final others = _people.where((p) => !p.autoMatched).toList();
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text(
          'From ${widget.fileName}. Pick your teams and the swimmers to '
          'bring in. Swimmers already in the app are ticked for you.',
        ),
      ),
      if (widget.meet.isSeasonal)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            'This is a Seasonal report with ${widget.meet.meets.length} '
            '${widget.meet.meets.length == 1 ? 'meet' : 'meets'}'
            '${widget.meet.startDate == null ? '' : ' (${formatDateRange(widget.meet.startDate!, widget.meet.endDate)})'}. '
            'Each meet is saved on its own, so it shows in Recent uploads '
            'and the Meet report. A meet already in the app is filled in '
            '(times already saved are not saved twice). Times with no seed '
            'use the swimmer\'s best from before that meet for Most '
            'improved.\n\n'
            '${widget.meet.meets.map((m) => '${formatDate(m.date)}: ${tidyMeetName(m.name)}').join('\n')}',
          ),
        ),
      if (_topTimes && !widget.meet.isSeasonal)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            '${widget.meet.swims.isEmpty ? 'This is a Relay Top Times report: the club\'s best relays' : 'This is a Top Times report: each swimmer\'s best times'}, '
            'each saved with its own meet and date'
            '${widget.meet.startDate == null ? '' : ' (${formatDateRange(widget.meet.startDate!, widget.meet.endDate)})'}. '
            'Times already in the app are not saved twice.',
          ),
        ),
      if (!_topTimes)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: TextField(
            controller: _meetName,
            decoration: const InputDecoration(labelText: 'Meet name'),
          ),
        ),
      if (!_topTimes)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event),
                label: Text(
                  _date == null
                      ? 'Pick the dates'
                      : formatDateRange(_date!, _endDate),
                ),
              ),
              if (widget.meet.dateIsGuess)
                Text(
                  'Check the dates: the PDF could mean other days.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      if (widget.meet.needsCourse) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            'This PDF doesn\'t say the pool length. Pick one:',
            style: text.bodyMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            emptySelectionAllowed: true,
            segments: const [
              ButtonSegment(value: 'lcm', label: Text('LCM (50 m pool)')),
              ButtonSegment(value: 'scm', label: Text('SCM (25 m pool)')),
            ],
            selected: {?_course},
            onSelectionChanged: (s) =>
                setState(() => _course = s.isEmpty ? null : s.first),
          ),
        ),
      ],
      _heading(context, 'Your team in this PDF'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          'Your club in results: ${side.teamNames.join(', ')}. '
          'Tick any others that are your club. The head coach can '
          'add team abbreviations (like XSSC) in the Club Management tab.',
          style: text.bodySmall,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final t in widget.meet.teams)
              FilterChip(
                label: Text('${t.key} (${t.value})'),
                selected: _teams!.contains(t.key),
                onSelected: (on) => setState(() {
                  on ? _teams!.add(t.key) : _teams!.remove(t.key);
                  _setUp(side);
                }),
              ),
          ],
        ),
      ),
      if (_teams!.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Tick your team above to see its swimmers.'),
        ),
      if (_people.isNotEmpty) ...[
        _heading(
          context,
          'Swimmers (${_people.where((p) => p.include).length} of '
          '${_people.length} ticked)',
        ),
        _allButtons(
          onAll: () => setState(() {
            for (final p in _people) {
              p.include = true;
            }
          }),
          onNone: () => setState(() {
            for (final p in _people) {
              p.include = false;
            }
          }),
        ),
        for (final p in found) _pickTile(side, p),
        if (others.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'Not in the app yet (${others.length}). Tick the ones to '
              'bring in: you can add or link them in the next step.',
              style: text.bodySmall,
            ),
          ),
          for (final p in others) _pickTile(side, p),
        ],
      ],
    ];
  }

  /// A swimmer in step 1: tick to bring in their times.
  Widget _pickTile(_ClubSide side, _Person p) {
    final s = p.first;
    final swimmer = _swimmer(side, p.swimmerId);
    final n = p.swims.length;
    return CheckboxListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      controlAffinity: ListTileControlAffinity.leading,
      value: p.include,
      onChanged: (v) => setState(() => p.include = v ?? false),
      title: Text(
        '${s.displayName}${s.age == null ? '' : ' (${s.age})'}  ·  ${s.team}',
      ),
      subtitle: Text(
        '$n ${n == 1 ? 'time' : 'times'}  ·  '
        '${swimmer == null ? 'Not in the app yet' : 'In the app: ${swimmer.fullName}'}',
      ),
    );
  }

  /// Step 2: every ticked swimmer with the times read for them. Names not
  /// in the app are added or linked here.
  List<Widget> _stepResults(BuildContext context, _ClubSide side) {
    final text = Theme.of(context).textTheme;
    final picked = _people.where((p) => p.include).toList();
    final missing = picked.where((p) => p.swimmerId == null).toList();
    final ready = picked.where((p) => p.swimmerId != null).toList();
    final candidates = _candidates(side, relays: false);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text(
          picked.isEmpty
              ? 'No swimmers ticked. Go back to tick some, or go on to the '
                    'relays.'
              : 'Check each swimmer and the times read from the PDF. Tap '
                    '"Not them? Change" if a time went to the wrong swimmer.',
        ),
      ),
      if (missing.isNotEmpty) ...[
        _heading(context, 'Not in the app yet (${missing.length})'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Add them as new swimmers, or link them to a swimmer already in '
            'the app (for a name spelled differently). Names left like this '
            'are skipped.',
            style: text.bodySmall,
          ),
        ),
        if (candidates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: OutlinedButton.icon(
              onPressed: () => _addAll(side, relays: false),
              icon: const Icon(Icons.group_add),
              label: Text('Add all ${candidates.length} as new swimmers'),
            ),
          ),
        for (final p in missing) _personTile(side, p),
      ],
      if (ready.isNotEmpty) ...[
        _heading(context, 'Swimmers and results (${ready.length})'),
        for (final p in ready) _personTile(side, p),
      ],
    ];
  }

  /// Step 3: the club's relays, all ticked to start.
  List<Widget> _stepRelays(BuildContext context, _ClubSide side) {
    final text = Theme.of(context).textTheme;
    final candidates = _candidates(side, people: false);
    final ticked = _relays.where((r) => r.include).length;
    return [
      if (_relays.isEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text('No relays for your team in this PDF.'),
        )
      else ...[
        _heading(context, 'Relays ($ticked of ${_relays.length} ticked)'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Kept for the Hall of Fame. Untick any relay you don\'t want to '
            'import. Tap a swimmer to change who it is.',
            style: text.bodySmall,
          ),
        ),
        _allButtons(
          onAll: () => setState(() {
            for (final r in _relays) {
              r.include = true;
            }
          }),
          onNone: () => setState(() {
            for (final r in _relays) {
              r.include = false;
            }
          }),
        ),
        if (candidates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: OutlinedButton.icon(
              onPressed: () => _addAll(side, people: false),
              icon: const Icon(Icons.group_add),
              label: Text(
                'Add relay swimmers not in the app (${candidates.length})',
              ),
            ),
          ),
        for (final r in _relays) _relayTile(side, r),
      ],
      if (widget.meet.skippedEvents.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(
            _topTimes
                ? 'Left out: ${widget.meet.skippedEvents.length} '
                      '${widget.meet.skippedEvents.length == 1 ? 'time' : 'times'} '
                      'in events the app doesn\'t keep '
                      '(${widget.meet.skippedEvents.toSet().take(4).join(', ')}).'
                : 'Left out: ${widget.meet.skippedEvents.length} diving, '
                      'yards or other events the app doesn\'t keep.',
            style: text.bodySmall,
          ),
        ),
    ];
  }

  Widget _heading(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _relayTile(_ClubSide side, _Relay r) {
    final x = r.relay;
    final gender = switch (x.gender) {
      'male' => 'Boys',
      'female' => 'Girls',
      _ => 'Mixed',
    };
    final title = [
      gender,
      if (x.ageGroup.isNotEmpty) x.ageGroup,
      x.label,
    ].join(' ');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              value: r.include,
              onChanged: (v) => setState(() => r.include = v ?? false),
              title: Text(
                '$title  ·  ${x.team} ${x.letter}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                x.meetName == null
                    ? formatSwimTime(x.timeCs)
                    : '${formatSwimTime(x.timeCs)}  ·  '
                          '${tidyMeetName(x.meetName!)}'
                          '${x.date == null ? '' : ' - ${formatDateRange(x.date!, null)}'}',
              ),
            ),
            if (x.legs.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Text(
                  'This PDF doesn\'t list the relay swimmers. Tap each one '
                  'to choose them (optional).',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            for (var leg = 1; leg <= r.legCount; leg++) _legRow(side, r, leg),
          ],
        ),
      ),
    );
  }

  Widget _legRow(_ClubSide side, _Relay r, int leg) {
    final printed = _printedLeg(r, leg);
    final swimmer = _swimmer(side, _legSwimmer(side, r, leg));
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: r.include ? () => _pickLeg(side, r, leg) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            SizedBox(width: 20, child: Text('$leg.')),
            Expanded(
              child: Text(
                printed == null
                    ? (swimmer?.fullName ?? 'Tap to choose')
                    : '${printed.displayName} (${printed.age})',
              ),
            ),
            Icon(
              swimmer == null ? Icons.help_outline : Icons.check_circle,
              size: 18,
              color: swimmer == null ? scheme.onSurfaceVariant : scheme.primary,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                swimmer == null
                    ? (printed == null ? '' : 'Not in the app')
                    : (printed == null ? '' : swimmer.fullName),
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _personTile(_ClubSide side, _Person p) {
    final s = p.first;
    final swimmer = _swimmer(side, p.swimmerId);
    final status = swimmer == null
        ? 'Not in the app yet'
        : p.added
        ? 'Added as ${swimmer.fullName}'
        : p.linked
        ? 'Linked to ${swimmer.fullName}'
        : swimmer.fullName;
    // A report with every time ever swum can list dozens: show the first
    // few and how many more.
    const shown = 20;
    final events = [
      for (final w in p.swims.take(shown))
        '${SwimEvent(w.stroke, w.distance).label} '
            '${w.dq ? 'DQ' : formatSwimTime(w.timeCs)}',
      if (p.swims.length > shown) 'and ${p.swims.length - shown} more',
    ].join(', ');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${s.displayName}'
                    '${s.age == null ? '' : ' (${s.age})'}  ·  ${s.team}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Icon(
                  swimmer == null ? Icons.block : Icons.check_circle,
                  size: 18,
                  color: swimmer == null
                      ? Theme.of(context).colorScheme.onSurfaceVariant
                      : Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    status,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
            const SizedBox(height: 4),
            Text(events, style: Theme.of(context).textTheme.bodySmall),
            Wrap(
              spacing: 4,
              children: [
                if (!p.added)
                  TextButton(
                    onPressed: () => _addSwimmer(side, p),
                    child: const Text('Add as new swimmer'),
                  ),
                TextButton(
                  onPressed: () => _sameAs(side, p),
                  child: Text(
                    p.autoMatched ? 'Not them? Change' : 'Same as...',
                  ),
                ),
                TextButton(
                  onPressed: () => _skip(p),
                  child: const Text('Leave out'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Same as...": pick the club swimmer a printed name belongs to.
class PickSwimmerDialog extends StatefulWidget {
  const PickSwimmerDialog({
    super.key,
    required this.printedName,
    required this.swimmers,
    required this.likelyIds,
    this.allowNone = false,
  });
  final String printedName;
  final List<Swimmer> swimmers;
  final List<String> likelyIds;

  /// Shows "Not in the app" (returns '').
  final bool allowNone;

  @override
  State<PickSwimmerDialog> createState() => PickSwimmerDialogState();
}

class PickSwimmerDialogState extends State<PickSwimmerDialog> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final q = normalizeName(_search);
    final likely = [
      for (final id in widget.likelyIds)
        ...widget.swimmers.where((s) => s.id == id),
    ];
    final rest =
        widget.swimmers.where((s) => !widget.likelyIds.contains(s.id)).toList()
          ..sort(compareSwimmers);
    final list = [...likely, ...rest]
        .where(
          (s) =>
              q.isEmpty ||
              nameKeyOf(s.firstName, s.lastName).contains(q) ||
              normalizeName(s.nickname ?? '').contains(q),
        )
        .toList();
    return AlertDialog(
      title: Text('Who is ${widget.printedName}?'),
      content: SizedBox(
        width: 400,
        height: 420,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Search swimmers',
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('No swimmer with that name.'))
                  : ListView(
                      children: [
                        for (final s in list)
                          ListTile(
                            dense: true,
                            title: Text(s.listName),
                            subtitle: Text('Age ${ageOn(s.birthDate)}'),
                            trailing: widget.likelyIds.contains(s.id)
                                ? const Text('Likely')
                                : null,
                            onTap: () => Navigator.pop(context, s.id),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.allowNone)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Not in the app'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
