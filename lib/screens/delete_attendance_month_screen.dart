import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../settings/settings_button.dart';
import '../logic.dart';
import '../models.dart';
import '../widgets/common.dart';

/// Head coach only: removes every attendance mark for one month (all
/// groups or the ones picked), whether it was uploaded from a PDF or
/// taken by hand. Sessions the upload added ("From attendance sheet") go
/// too; the weekly sessions stay, so the month can be uploaded again.
class DeleteAttendanceMonthScreen extends StatefulWidget {
  const DeleteAttendanceMonthScreen({super.key, required this.club});
  final Membership club;

  @override
  State<DeleteAttendanceMonthScreen> createState() =>
      _DeleteAttendanceMonthScreenState();
}

/// What a month holds, from a dry run.
typedef _Counts = ({int marks, int days, int sessions, int sheetSessions});

class _DeleteAttendanceMonthScreenState
    extends State<DeleteAttendanceMonthScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<Group>? _groups;
  Set<String> _picked = {};
  Future<_Counts>? _counts;
  bool _deleting = false;

  /// True once something was deleted, so the dashboard reloads.
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _loadGroups();
  }

  Future<void> _loadGroups() async {
    try {
      final rows = await db
          .from('groups')
          .select()
          .eq('club_id', widget.club.clubId);
      final groups = sortGroups([
        for (final r in rows)
          if (r['archived_at'] == null) Group.fromRow(r),
      ]);
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _picked = {for (final g in groups) g.id};
        _counts = _count();
      });
    } catch (_) {
      if (mounted) setState(() => _groups = const []);
    }
  }

  bool get _allPicked => _groups != null && _picked.length == _groups!.length;

  String get _monthText =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}-01';

  Future<Map<String, dynamic>> _call({required bool dryRun}) async {
    final result = await db.rpc(
      'delete_attendance_month',
      params: {
        'p_club_id': widget.club.clubId,
        'p_month': _monthText,
        // Every group = no filter, so archived groups' old marks go too.
        'p_group_ids': _allPicked ? null : _picked.toList(),
        'p_dry_run': dryRun,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<_Counts> _count() async {
    final r = await _call(dryRun: true);
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    return (
      marks: n('marks'),
      days: n('days'),
      sessions: n('sessions'),
      sheetSessions: n('sheet_sessions'),
    );
  }

  void _recount() =>
      setState(() => _counts = _picked.isEmpty ? null : _count());

  void _moveMonth(int by) {
    setState(() => _month = DateTime(_month.year, _month.month + by));
    _recount();
  }

  void _toggle(String groupId, bool on) {
    setState(() => on ? _picked.add(groupId) : _picked.remove(groupId));
    _recount();
  }

  String _groupsText() {
    if (_allPicked) return 'all groups';
    final names = [
      for (final g in _groups ?? const <Group>[])
        if (_picked.contains(g.id)) g.name,
    ];
    return names.join(', ');
  }

  Future<void> _delete(_Counts counts) async {
    final month = monthLabel(_month);
    final ok = await confirm(
      context,
      title: 'Delete $month attendance?',
      message:
          'This removes ${counts.marks} attendance '
          '${counts.marks == 1 ? 'mark' : 'marks'} for ${_groupsText()} in '
          '$month, both uploaded and taken by hand. It can\'t be undone, '
          'but you can upload the sheet or take attendance again.',
      yes: 'Delete',
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    var deleted = 0;
    final worked = await runAction(context, () async {
      final r = await _call(dryRun: false);
      deleted = (r['marks'] as num?)?.toInt() ?? 0;
    });
    if (!mounted) return;
    setState(() => _deleting = false);
    if (worked) {
      _changed = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Deleted $deleted ${deleted == 1 ? 'mark' : 'marks'} from $month.',
          ),
        ),
      );
      _recount();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final groups = _groups;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Delete attendance for a month'),
          actions: const [TopBarEnd()],
        ),
        body: PageWidth(
          maxWidth: 560,
          child: groups == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Use this when a sheet went into the wrong month, or a '
                      'month was logged by mistake. Every mark in the month '
                      'is removed, whether it was uploaded or taken by hand.',
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Month before',
                          icon: const Icon(Icons.chevron_left),
                          onPressed: _deleting ? null : () => _moveMonth(-1),
                        ),
                        SizedBox(
                          width: 180,
                          child: Text(
                            monthLabel(_month),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Month after',
                          icon: const Icon(Icons.chevron_right),
                          onPressed: _deleting ? null : () => _moveMonth(1),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Groups',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilterChip(
                          label: const Text('All groups'),
                          selected: _allPicked,
                          onSelected: _deleting
                              ? null
                              : (on) {
                                  setState(
                                    () => _picked = on
                                        ? {for (final g in groups) g.id}
                                        : {},
                                  );
                                  _recount();
                                },
                        ),
                        for (final g in groups)
                          FilterChip(
                            label: Text(g.name),
                            selected: _picked.contains(g.id),
                            onSelected: _deleting
                                ? null
                                : (on) => _toggle(g.id, on),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (_picked.isEmpty)
                      const Text('Pick at least one group.')
                    else
                      FutureBuilder<_Counts>(
                        future: _counts,
                        builder: (context, snap) {
                          if (snap.hasError) {
                            final e = snap.error;
                            return Text(
                              e is PostgrestException
                                  ? e.message
                                  : 'Could not check that month. Check your '
                                        'connection and try again.',
                              style: TextStyle(color: scheme.error),
                            );
                          }
                          final c = snap.data;
                          if (c == null) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (c.marks == 0) {
                            return Text(
                              'No attendance in ${monthLabel(_month)} for '
                              '${_groupsText()}.',
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '${monthLabel(_month)} has ${c.marks} '
                                '${c.marks == 1 ? 'mark' : 'marks'} on '
                                '${c.days} ${c.days == 1 ? 'day' : 'days'} '
                                '(${c.sessions} '
                                '${c.sessions == 1 ? 'session' : 'sessions'}) '
                                'for ${_groupsText()}.',
                              ),
                              if (c.sheetSessions > 0) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '${c.sheetSessions} '
                                  '${c.sheetSessions == 1 ? 'session was' : 'sessions were'} '
                                  'added by an uploaded sheet and will be '
                                  'removed too.',
                                ),
                              ],
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: scheme.error,
                                  foregroundColor: scheme.onError,
                                ),
                                icon: _deleting
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.delete_outline),
                                label: Text(
                                  'Delete ${monthLabel(_month)} attendance',
                                ),
                                onPressed: _deleting ? null : () => _delete(c),
                              ),
                            ],
                          );
                        },
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
