import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../dues.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';

/// The club's monthly fee and the Dues list: who has paid this month.
///
/// Only the head coach and secretaries open this (the database refuses
/// everyone else). Only the head coach changes the fee and reminders.
class DuesScreen extends StatefulWidget {
  const DuesScreen({super.key, required this.club});
  final Membership club;

  @override
  State<DuesScreen> createState() => _DuesScreenState();
}

/// The fee and reminder settings, as saved.
class DuesSettings {
  DuesSettings({
    required this.fee,
    required this.dueDay,
    required this.daysBefore,
    required this.daysAfter,
    required this.remindSwimmers,
    required this.enabled,
    required this.startMonth,
    required this.canEdit,
  });

  factory DuesSettings.fromRow(Map<String, dynamic> r) => DuesSettings(
    fee: (r['monthly_fee'] as num?) ?? 0,
    dueDay: (r['due_day'] as num?)?.toInt() ?? 5,
    daysBefore: (r['remind_days_before'] as num?)?.toInt() ?? 3,
    daysAfter: (r['remind_days_after'] as num?)?.toInt() ?? 3,
    remindSwimmers: r['remind_swimmers'] == true,
    enabled: r['enabled'] != false,
    startMonth: DateTime.parse(r['start_month'] as String),
    canEdit: r['can_edit'] == true,
  );

  final num fee;
  final int dueDay;
  final int daysBefore;
  final int daysAfter;
  final bool remindSwimmers;
  final bool enabled;
  final DateTime startMonth;
  final bool canEdit;
}

class _Row {
  _Row(
    this.id,
    this.name,
    this.group,
    this.paid,
    this.markedBy,
    this.fee,
    this.feeName,
  );
  final String id;
  final String name;
  final String? group;
  bool paid;
  final String? markedBy;

  /// What this swimmer pays a month (null before the amounts update).
  final num? fee;

  /// The named fee they are on ("Varsity"), "Special amount", or null
  /// for the club fee.
  final String? feeName;

  /// A special amount of 0: nothing to pay.
  bool get free => fee != null && fee! <= 0;
}

/// A named fee the club made, like "Varsity ₱2,000", maybe only in some
/// months ("in April to June", free the other months).
class FeeType {
  FeeType(this.id, this.name, this.fee, this.swimmers, [this.months]);
  factory FeeType.fromRow(Map<String, dynamic> r) => FeeType(
    r['id'] as String,
    r['name'] as String? ?? '',
    (r['monthly_fee'] as num?) ?? 0,
    (r['swimmers'] as num?)?.toInt() ?? 0,
    (r['charge_months'] as List?)?.map((m) => (m as num).toInt()).toList(),
  );
  final String id;
  final String name;
  final num fee;
  final int swimmers;

  /// Months it charges in (1 = January). Null = every month.
  final List<int>? months;

  /// "April to June", or null for every month.
  String? get monthsText => chargeMonthsText(months);

  /// "Varsity  ·  ₱2,000" or "Varsity  ·  ₱2,000 in April to June".
  String get label {
    final when = monthsText;
    return '$name  ·  ${formatPeso(fee)}${when == null ? '' : ' in $when'}';
  }
}

/// Everything the Dues screen shows.
class _DuesData {
  _DuesData(this.settings, this.rows, this.types);
  final DuesSettings? settings;
  final List<_Row> rows;

  /// Null when the "different amounts" SQL update hasn't been run yet.
  final List<FeeType>? types;
}

/// What the "Fee" dialog picked: the club fee, a named fee, or a special
/// amount.
class _FeeChoice {
  const _FeeChoice({this.typeId, this.custom, this.careOf, this.holdUntil});
  final String? typeId;
  final num? custom;

  /// Someone else covers them ("Care of ___").
  final String? careOf;

  /// On hold up to and including this month.
  final DateTime? holdUntil;
}

class _DuesScreenState extends State<DuesScreen> {
  DateTime _month = firstOfMonth(DateTime.now());
  late Future<_DuesData> _data = _load();
  final Set<String> _saving = {};

  /// The group showing (its name), or [allGroups]. Null until the list
  /// first loads, then the first group.
  String? _group;
  bool _unpaidOnly = false;

  /// The search box, and whether a search looks in every group.
  final _search = TextEditingController();
  bool _searchAllGroups = true;

  /// " in Juniors 1" when the list is one group, else "".
  String get _inGroupText =>
      _group == allGroups ||
          (_search.text.trim().isNotEmpty && _searchAllGroups)
      ? ''
      : ' in $_group';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _bulkBusy = false;

  /// Swimmers picked in "Choose swimmers" mode (ids), or null when not
  /// choosing.
  Set<String>? _selected;

  /// The last data shown, for the bar at the bottom while choosing.
  _DuesData? _last;

  String get _clubId => widget.club.clubId;
  Future<List<FeeType>?> _loadTypes() async {
    try {
      final rows = await db.rpc(
        'dues_fee_types_get',
        params: {'p_club_id': _clubId},
      );
      return [
        for (final r in rows as List)
          FeeType.fromRow(Map<String, dynamic>.from(r)),
      ];
    } catch (_) {
      return null;
    }
  }

  Future<_DuesData> _load() async {
    final results = await Future.wait<dynamic>([
      db.rpc('dues_settings_get', params: {'p_club_id': _clubId}),
      rpcAllRows(
        'dues_list',
        params: {'p_club_id': _clubId, 'p_month': dbDate(_month)},
      ),
      _loadTypes(),
    ]);
    final s = results[0] as List;
    final rows = [
      for (final r in results[1] as List)
        _Row(
          r['swimmer_id'] as String,
          '${r['last_name']}, ${r['first_name']}',
          r['group_name'] as String?,
          r['paid'] == true,
          r['marked_by_name'] as String?,
          r['monthly_fee'] as num?,
          r['fee_name'] as String?,
        ),
    ];
    return _DuesData(
      s.isEmpty
          ? null
          : DuesSettings.fromRow(Map<String, dynamic>.from(s.first)),
      rows,
      results[2] as List<FeeType>?,
    );
  }

  void _refresh() => setState(() => _data = _load());

  void _moveMonth(int by) {
    _month = addMonths(_month, by);
    _refresh();
  }

  Future<void> _togglePaid(_Row row, bool paid) async {
    setState(() => _saving.add(row.id));
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_dues_paid',
        params: {
          'p_swimmer_id': row.id,
          'p_month': dbDate(_month),
          'p_paid': paid,
        },
      ),
    );
    if (!mounted) return;
    setState(() {
      _saving.remove(row.id);
      if (ok) row.paid = paid;
    });
  }

  Future<void> _editSettings(DuesSettings? current) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _SettingsDialog(clubId: _clubId, current: current),
    );
    if (saved == true && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Monthly dues'),
        actions: const [TopBarEnd()],
      ),
      bottomNavigationBar: _selected == null ? null : _selectionBar(context),
      body: FutureBuilder<_DuesData>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return LoadState(error: snapshot.error, onRetry: _refresh);
          }
          _last = data;
          final settings = data.settings;
          final rows = data.rows;
          final types = data.types;
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _settingsCard(context, settings),
                if (settings != null && types != null)
                  _typesCard(context, types),
                if (settings != null) ...[
                  _monthBar(context),
                  ..._list(context, settings, rows, types),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _settingsCard(BuildContext context, DuesSettings? s) {
    final text = Theme.of(context).textTheme;
    final lines = s == null
        ? [
            'Set the monthly fee and the day it is due. Parents get '
                'a reminder before the due day, and another if it is '
                'still unpaid after.',
          ]
        : [
            'Club fee ${formatPeso(s.fee)} a month, due on the '
                '${ordinal(s.dueDay)}${s.dueDay > 28 ? ' (or the last day of shorter months)' : ''}.',
            s.enabled
                ? 'Parents get a reminder ${s.daysBefore == 0 ? 'on the due day' : '${s.daysBefore} day${s.daysBefore == 1 ? '' : 's'} before'}'
                      ', and another ${s.daysAfter} day${s.daysAfter == 1 ? '' : 's'} after if unpaid.'
                : 'Reminders are turned off.',
            s.remindSwimmers
                ? 'Swimmers with a login also get the reminder (without the amount).'
                : 'Swimmers don\'t get reminders.',
            'Dues count from ${monthAndYear(s.startMonth)}.',
          ];
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fee and reminders', style: text.titleMedium),
            const SizedBox(height: 6),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4, right: 8),
                child: Text(l),
              ),
            if (s == null || s.canEdit)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _editSettings(s),
                  icon: Icon(s == null ? Icons.add : Icons.edit),
                  label: Text(s == null ? 'Set monthly fee' : 'Change'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _monthBar(BuildContext context) {
    final thisMonth = firstOfMonth(DateTime.now());
    final latest = addMonths(thisMonth, 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: 'Earlier month',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _moveMonth(-1),
          ),
          Text(
            monthAndYear(_month),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          IconButton(
            tooltip: 'Later month',
            icon: const Icon(Icons.chevron_right),
            // Up to next month, for families who pay ahead.
            onPressed: _month.isBefore(latest) ? () => _moveMonth(1) : null,
          ),
        ],
      ),
    );
  }

  List<Widget> _list(
    BuildContext context,
    DuesSettings s,
    List<_Row> rows,
    List<FeeType>? types,
  ) {
    if (_month.isBefore(s.startMonth)) {
      return [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Dues start in ${monthAndYear(s.startMonth)}. Nothing to '
            'track for ${monthAndYear(_month)}.',
          ),
        ),
      ];
    }
    final groups = duesGroupNames([for (final r in rows) r.group]);
    // The first time, show the first group rather than the whole team.
    _group ??= groups.isEmpty ? allGroups : groups.first;
    if (_group != allGroups && !groups.contains(_group)) _group = allGroups;
    final query = _search.text.trim();
    // Searching "all groups" looks past the group chip.
    final everyGroup =
        _group == allGroups || (query.isNotEmpty && _searchAllGroups);
    final inGroup = [
      for (final r in rows)
        if ((everyGroup || (r.group ?? noGroup) == _group) &&
            matchesSearch(r.name, query))
          r,
    ];
    final shown = [
      for (final r in inGroup)
        if (!_unpaidOnly || !r.paid) r,
    ];
    final owing = inGroup.where((r) => !r.free).toList();
    final paid = owing.where((r) => r.paid).length;
    final unpaidShown = shown.where((r) => !r.paid && !r.free).toList();
    final canSetFees = s.canEdit && types != null;
    final text = Theme.of(context).textTheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search swimmers',
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
            ),
            if (_group != allGroups)
              FilterChip(
                label: const Text('Search all groups'),
                selected: _searchAllGroups,
                onSelected: (v) => setState(() => _searchAllGroups = v),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final g in [allGroups, ...groups])
              ChoiceChip(
                label: Text(g),
                selected: _group == g,
                onSelected: (_) => setState(() => _group = g),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: const Text('Unpaid only'),
              selected: _unpaidOnly,
              onSelected: (v) => setState(() => _unpaidOnly = v),
            ),
            if (_selected != null) ...[
              FilledButton.tonalIcon(
                onPressed: () => setState(
                  () =>
                      _selected = {..._selected!, for (final r in shown) r.id},
                ),
                icon: const Icon(Icons.select_all),
                label: Text('Select all ${shown.length} shown'),
              ),
              TextButton(
                onPressed: () => setState(() => _selected = {}),
                child: const Text('Clear'),
              ),
            ] else ...[
              OutlinedButton.icon(
                onPressed: shown.isEmpty
                    ? null
                    : () => setState(() => _selected = {}),
                icon: const Icon(Icons.checklist),
                label: const Text('Choose swimmers'),
              ),
              if (unpaidShown.isNotEmpty)
                FilledButton.tonalIcon(
                  onPressed: _bulkBusy
                      ? null
                      : () => _markMany(unpaidShown, true),
                  icon: const Icon(Icons.done_all),
                  label: Text('Mark all ${unpaidShown.length} shown as paid'),
                )
              else if (shown.any((r) => r.paid))
                TextButton.icon(
                  onPressed: _bulkBusy
                      ? null
                      : () => _markMany([
                          for (final r in shown)
                            if (r.paid) r,
                        ], false),
                  icon: const Icon(Icons.remove_done),
                  label: const Text('Untick all shown'),
                ),
              if (canSetFees && shown.isNotEmpty)
                TextButton.icon(
                  onPressed: _bulkBusy
                      ? null
                      : () => _setFee(shown, types, s.fee),
                  icon: const Icon(Icons.sell_outlined),
                  label: Text('Set fee for all ${shown.length} shown'),
                ),
            ],
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Text(
          '$paid of ${owing.length} paid'
          '${everyGroup ? '' : ' in $_group'}'
          '${query.isEmpty ? '' : ' matching "$query"'}  ·  due '
          '${formatDayShort(dueDateIn(_month, s.dueDay))}. '
          '${_selected != null ? 'Tick the swimmers you want, then use the buttons at the bottom.' : 'Tick a swimmer when their family pays.'}',
          style: text.bodySmall,
        ),
      ),
      if (rows.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('No swimmers in the club yet.'),
        )
      else if (inGroup.isEmpty && query.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No swimmer matches "$query"'
            '${everyGroup ? '' : ' in $_group. Try Search all groups'}.',
          ),
        )
      else if (shown.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Everyone shown here has paid.'),
        ),
      for (final r in shown)
        CheckboxListTile(
          value: _selected != null ? _selected!.contains(r.id) : r.paid,
          onChanged: _selected != null
              ? (v) => setState(
                  () => v == true
                      ? _selected!.add(r.id)
                      : _selected!.remove(r.id),
                )
              : _saving.contains(r.id) || _bulkBusy || r.free
              ? null
              : (v) => _togglePaid(r, v == true),
          title: Text(r.name),
          subtitle: Text(
            [
              if (r.group != null && everyGroup) r.group!,
              if (r.fee != null)
                r.free
                    ? (r.feeName ?? 'Free')
                    : '${r.feeName ?? 'Club fee'} ${formatPeso(r.fee!)}',
              if (!r.free && r.paid)
                'Paid${r.markedBy == null ? '' : ' (ticked by ${r.markedBy})'}',
              if (!r.free && !r.paid) 'Not paid',
            ].join('  ·  '),
          ),
          secondary: canSetFees && _selected == null
              ? IconButton(
                  tooltip: 'Change fee',
                  icon: const Icon(Icons.sell_outlined),
                  onPressed: _bulkBusy
                      ? null
                      : () => _setFee([r], types, s.fee),
                )
              : null,
          controlAffinity: ListTileControlAffinity.leading,
        ),
    ];
  }

  /// The bar at the bottom while choosing swimmers: how many are picked,
  /// and what to do with them.
  Widget _selectionBar(BuildContext context) {
    final data = _last;
    final picked = [
      if (data != null)
        for (final r in data.rows)
          if (_selected!.contains(r.id)) r,
    ];
    final s = data?.settings;
    final types = data?.types;
    final none = picked.isEmpty || _bulkBusy;
    return BottomAppBar(
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${picked.length} selected',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (s != null && s.canEdit && types != null)
            FilledButton.icon(
              onPressed: none
                  ? null
                  : () async {
                      await _setFee(picked, types, s.fee);
                      if (mounted) setState(() => _selected = null);
                    },
              icon: const Icon(Icons.sell_outlined),
              label: const Text('Set fee'),
            ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: none
                ? null
                : () async {
                    final owing = [
                      for (final r in picked)
                        if (!r.free && !r.paid) r,
                    ];
                    if (owing.isEmpty) return;
                    await _markMany(owing, true);
                    if (mounted) setState(() => _selected = null);
                  },
            child: const Text('Mark paid'),
          ),
          IconButton(
            tooltip: 'Stop choosing',
            onPressed: () => setState(() => _selected = null),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  /// The named fees: what they cost and how many swimmers are on each.
  Widget _typesCard(BuildContext context, List<FeeType> types) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Other fees', style: text.titleMedium),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                types.isEmpty
                    ? 'Everyone pays the club fee. Add other fees (like '
                          'Varsity) and put swimmers on them with the tag '
                          'button on the list below.'
                    : 'Swimmers not on one of these pay the club fee. Use '
                          'the tag button on the list below to change a '
                          'swimmer\'s fee.',
                style: text.bodySmall,
              ),
            ),
            for (final t in types)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(t.label),
                subtitle: Text(
                  '${t.swimmers} swimmer${t.swimmers == 1 ? '' : 's'}'
                  '${t.monthsText == null ? '' : '  ·  free the other months'}',
                ),
                trailing: IconButton(
                  tooltip: 'Change or delete',
                  icon: const Icon(Icons.edit),
                  onPressed: () => _editType(t),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _editType(null),
                icon: const Icon(Icons.add),
                label: const Text('Add a fee'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Add a named fee ([type] null) or change / delete one.
  Future<void> _editType(FeeType? type) async {
    final name = TextEditingController(text: type?.name ?? '');
    final amount = TextEditingController(
      text: type == null ? '' : _plainAmount(type.fee),
    );
    String? error;
    // Null = every month, else the months it charges in.
    Set<int>? months = type?.months?.toSet();
    final answer = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(type == null ? 'Add a fee' : 'Change fee'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: type == null,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'e.g. Varsity',
                ),
              ),
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Fee per month',
                  prefixText: '₱ ',
                  errorText: error,
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Only in some months'),
                subtitle: const Text('Free in the months not picked.'),
                value: months != null,
                onChanged: (on) =>
                    setState(() => months = on ? (months ?? <int>{}) : null),
              ),
              if (months != null)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var m = 1; m <= 12; m++)
                      FilterChip(
                        label: Text(shortMonthName(m)),
                        selected: months!.contains(m),
                        onSelected: (on) => setState(() {
                          on ? months!.add(m) : months!.remove(m);
                        }),
                      ),
                  ],
                ),
            ],
          ),
          actions: [
            if (type != null)
              TextButton(
                onPressed: () => Navigator.pop(context, 'delete'),
                child: const Text('Delete'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty ||
                    parsePesos(amount.text) == null) {
                  setState(
                    () => error = 'Type a name and an amount, like 2000.',
                  );
                  return;
                }
                if (months != null && months!.isEmpty) {
                  setState(
                    () => error =
                        'Pick the months it charges in, or '
                        'turn off "Only in some months".',
                  );
                  return;
                }
                Navigator.pop(context, 'save');
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || answer == null) return;
    bool ok;
    if (answer == 'delete') {
      final yes = await confirm(
        context,
        title: 'Delete ${type!.name}?',
        message: type.swimmers == 0
            ? 'No swimmer is on this fee.'
            : 'Its ${type.swimmers} swimmer${type.swimmers == 1 ? '' : 's'} '
                  'go back to the club fee.',
        yes: 'Delete',
      );
      if (!yes || !mounted) return;
      ok = await runAction(
        context,
        () => db.rpc('delete_dues_fee_type', params: {'p_id': type.id}),
        done: '${type.name} deleted.',
      );
    } else {
      ok = await runAction(
        context,
        () => db.rpc(
          'save_dues_fee_type',
          params: {
            'p_club_id': _clubId,
            'p_id': type?.id,
            'p_name': name.text,
            'p_monthly_fee': parsePesos(amount.text),
            // Months need the newest SQL update; only send them when used.
            if (months != null || type?.months != null)
              'p_charge_months': months == null
                  ? null
                  : (months!.toList()..sort()),
          },
        ),
        done: 'Fee saved.',
      );
    }
    if (ok && mounted) _refresh();
  }

  /// Puts [rows] on the club fee, a named fee or a special amount.
  Future<void> _setFee(
    List<_Row> rows,
    List<FeeType> types,
    num clubFee,
  ) async {
    final one = rows.length == 1;
    final choice = await showDialog<_FeeChoice>(
      context: context,
      builder: (_) => _FeeDialog(
        title: one
            ? 'Fee for ${rows.first.name}'
            : 'Fee for ${rows.length} swimmers'
                  '$_inGroupText',
        types: types,
        clubFee: clubFee,
        allowSpecial: true,
        current: one ? rows.first : null,
        fromMonth: _month,
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => _bulkBusy = true);
    final ok = await runAction(
      context,
      () => choice.holdUntil != null
          ? db.rpc(
              'set_dues_hold',
              params: {
                'p_swimmer_ids': [for (final r in rows) r.id],
                'p_from_month': dbDate(_month),
                'p_until_month': dbDate(choice.holdUntil!),
              },
            )
          : choice.careOf != null
          ? db.rpc(
              'set_swimmer_dues_care_of',
              params: {
                'p_swimmer_ids': [for (final r in rows) r.id],
                'p_care_of': choice.careOf,
              },
            )
          : db.rpc(
              'set_swimmer_dues_fee',
              params: {
                'p_swimmer_ids': [for (final r in rows) r.id],
                'p_fee_type_id': choice.typeId,
                'p_custom_fee': choice.custom,
              },
            ),
      done: one ? 'Fee changed.' : 'Fee changed for ${rows.length} swimmers.',
    );
    if (!mounted) return;
    setState(() => _bulkBusy = false);
    if (ok) _refresh();
  }

  /// Ticks (or unticks) everyone in [rows] in one go, after asking.
  Future<void> _markMany(List<_Row> rows, bool paid) async {
    final where = _inGroupText;
    final yes = await confirm(
      context,
      title: paid
          ? 'Mark ${rows.length} swimmers$where as paid?'
          : 'Untick ${rows.length} swimmers$where?',
      message: paid
          ? 'They are ticked as paid for ${monthAndYear(_month)} and '
                'their families stop getting reminders this month.'
          : 'They go back to not paid for ${monthAndYear(_month)}.',
      yes: paid ? 'Mark paid' : 'Untick',
    );
    if (!yes || !mounted) return;
    setState(() => _bulkBusy = true);
    final ok = await runAction(
      context,
      () => db.rpc(
        'set_dues_paid_many',
        params: {
          'p_swimmer_ids': [for (final r in rows) r.id],
          'p_month': dbDate(_month),
          'p_paid': paid,
        },
      ),
      done: paid
          ? '${rows.length} marked as paid.'
          : '${rows.length} unticked.',
    );
    if (!mounted) return;
    setState(() => _bulkBusy = false);
    if (ok) _refresh();
  }
}

String _plainAmount(num n) =>
    n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(2);

/// Pick a fee: the club fee, one of the named fees, or a special amount.
class _FeeDialog extends StatefulWidget {
  const _FeeDialog({
    required this.title,
    required this.types,
    required this.clubFee,
    required this.allowSpecial,
    this.current,
    required this.fromMonth,
  });
  final String title;

  /// The month showing on the Dues list: a hold starts here.
  final DateTime fromMonth;

  /// The one swimmer being changed, to start on their current fee.
  final _Row? current;
  final List<FeeType> types;
  final num clubFee;
  final bool allowSpecial;

  @override
  State<_FeeDialog> createState() => _FeeDialogState();
}

class _FeeDialogState extends State<_FeeDialog> {
  // '' = club fee, 'free', 'careof', 'special' = special amount, else a
  // named fee's id.
  String _picked = '';
  final _amount = TextEditingController();
  final _careOf = TextEditingController();
  String? _error;
  late DateTime _holdUntil = widget.fromMonth;

  @override
  void initState() {
    super.initState();
    final r = widget.current;
    final name = r?.feeName;
    if (r == null || name == null) return;
    if (name.startsWith('On hold')) {
      _picked = 'hold';
    } else if (name == 'Free') {
      _picked = 'free';
    } else if (name.startsWith('Care of ')) {
      _picked = 'careof';
      _careOf.text = name.substring(8);
    } else if (name == 'Special amount') {
      _picked = 'special';
      if (r.fee != null) _amount.text = _plainAmount(r.fee!);
    } else {
      const freeMonth = ' (free this month)';
      final typeName = name.endsWith(freeMonth)
          ? name.substring(0, name.length - freeMonth.length)
          : name;
      for (final t in widget.types) {
        if (t.name == typeName) _picked = t.id;
      }
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _careOf.dispose();
    super.dispose();
  }

  void _done() {
    if (_picked == 'hold') {
      Navigator.pop(context, _FeeChoice(holdUntil: _holdUntil));
    } else if (_picked == 'free') {
      Navigator.pop(context, const _FeeChoice(custom: 0));
    } else if (_picked == 'careof') {
      final who = _careOf.text.trim();
      if (who.isEmpty) {
        setState(() => _error = 'Type who covers them.');
        return;
      }
      Navigator.pop(context, _FeeChoice(careOf: who));
    } else if (_picked == 'special') {
      final n = parsePesos(_amount.text);
      if (n == null) {
        setState(() => _error = 'Type an amount, like 3000.');
        return;
      }
      Navigator.pop(context, _FeeChoice(custom: n));
    } else {
      Navigator.pop(
        context,
        _FeeChoice(typeId: _picked.isEmpty ? null : _picked),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: RadioGroup<String>(
          groupValue: _picked,
          onChanged: (v) => setState(() => _picked = v ?? ''),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: '',
                title: Text('Club fee  ·  ${formatPeso(widget.clubFee)}'),
              ),
              for (final t in widget.types)
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: t.id,
                  title: Text(t.label),
                  subtitle: t.monthsText == null
                      ? null
                      : const Text('Free the other months.'),
                ),
              if (widget.allowSpecial) ...[
                const RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: 'free',
                  title: Text('Free'),
                  subtitle: Text('No dues and no reminders.'),
                ),
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: 'hold',
                  title: const Text('On hold'),
                  subtitle: Text(
                    'Pays nothing from ${monthAndYear(widget.fromMonth)} '
                    'until the month you pick, then goes back to their fee.',
                  ),
                ),
                if (_picked == 'hold')
                  DropdownButtonFormField<DateTime>(
                    initialValue: _holdUntil,
                    decoration: const InputDecoration(
                      labelText: 'On hold until (this month included)',
                    ),
                    items: [
                      for (var i = 0; i < 24; i++)
                        DropdownMenuItem(
                          value: addMonths(widget.fromMonth, i),
                          child: Text(
                            monthAndYear(addMonths(widget.fromMonth, i)),
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _holdUntil = v);
                    },
                  ),
                const RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: 'careof',
                  title: Text('Care of ...'),
                  subtitle: Text(
                    'Someone else covers them (a sponsor, the school). '
                    'The family pays nothing.',
                  ),
                ),
                if (_picked == 'careof')
                  TextField(
                    controller: _careOf,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Care of',
                      hintText: 'e.g. Xavier School',
                      errorText: _error,
                    ),
                  ),
                const RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: 'special',
                  title: Text('Special amount'),
                  subtitle: Text('A discount or scholarship.'),
                ),
                if (_picked == 'special')
                  TextField(
                    controller: _amount,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount per month',
                      prefixText: '₱ ',
                      errorText: _error,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _done, child: const Text('Save')),
      ],
    );
  }
}

/// The club fee and reminder settings.
class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog({required this.clubId, required this.current});
  final String clubId;
  final DuesSettings? current;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  late final _fee = TextEditingController(
    text: widget.current == null ? '' : _plain(widget.current!.fee),
  );
  late int _dueDay = widget.current?.dueDay ?? 5;
  late int _before = widget.current?.daysBefore ?? 3;
  late int _after = widget.current?.daysAfter ?? 3;
  late bool _swimmers = widget.current?.remindSwimmers ?? false;
  late bool _enabled = widget.current?.enabled ?? true;
  String? _error;
  bool _busy = false;

  static String _plain(num n) =>
      n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(2);

  @override
  void dispose() {
    _fee.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final fee = num.tryParse(_fee.text.replaceAll(RegExp(r'[,\s₱]'), ''));
    if (fee == null || fee <= 0) {
      setState(() => _error = 'Type the fee in pesos, like 3000.');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    final ok = await runAction(
      context,
      () => db.rpc(
        'save_dues_settings',
        params: {
          'p_club_id': widget.clubId,
          'p_monthly_fee': fee,
          'p_due_day': _dueDay,
          'p_remind_days_before': _before,
          'p_remind_days_after': _after,
          'p_remind_swimmers': _swimmers,
          'p_enabled': _enabled,
        },
      ),
      done: 'Monthly dues saved.',
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  Widget _dropdown(
    String label,
    int value,
    List<int> options,
    String Function(int) text,
    ValueChanged<int> onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DropdownButtonFormField<int>(
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final o in options)
            DropdownMenuItem(value: o, child: Text(text(o))),
        ],
        onChanged: (v) {
          if (v != null) setState(() => onChanged(v));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Club fee'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('What swimmers pay unless you put them on another fee.'),
            const SizedBox(height: 8),
            TextField(
              controller: _fee,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Fee per month',
                prefixText: '₱ ',
                errorText: _error,
              ),
            ),
            _dropdown(
              'Due on',
              _dueDay,
              [for (var d = 1; d <= 31; d++) d],
              (d) => 'The ${ordinal(d)} of each month',
              (v) => _dueDay = v,
            ),
            _dropdown(
              'First reminder',
              _before,
              const [0, 1, 2, 3, 5, 7],
              (d) => d == 0
                  ? 'On the due day'
                  : '$d day${d == 1 ? '' : 's'} before',
              (v) => _before = v,
            ),
            _dropdown(
              'If still unpaid, remind again',
              _after,
              const [1, 2, 3, 5, 7, 10, 14],
              (d) => '$d day${d == 1 ? '' : 's'} after the due day',
              (v) => _after = v,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Swimmers also get reminders'),
              subtitle: const Text(
                'Swimmers with their own login get "your dues are unpaid". '
                'They never see the amount.',
              ),
              value: _swimmers,
              onChanged: (v) => setState(() => _swimmers = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Send reminders'),
              subtitle: const Text(
                'Turn off to pause dues: no reminders, and parents '
                'don\'t see dues on their child\'s card.',
              ),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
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
          onPressed: _busy ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
