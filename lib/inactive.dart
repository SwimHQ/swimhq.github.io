import 'package:material_ui/material_ui.dart';

import 'logic.dart';
import 'models.dart';
import 'widgets/common.dart';

/// A time a swimmer was inactive: they stopped coming, or a coach marked
/// them. The database decides when it starts and ends.
class SwimmerBreak {
  SwimmerBreak({
    required this.swimmerId,
    required this.missedFrom,
    required this.inactiveOn,
    this.activeOn,
    required this.automatic,
  });

  factory SwimmerBreak.fromRow(Map<String, dynamic> r) => SwimmerBreak(
    swimmerId: r['swimmer_id'] as String,
    missedFrom: DateTime.parse(r['missed_from'] as String),
    inactiveOn: DateTime.parse(r['inactive_on'] as String),
    activeOn: r['active_on'] == null
        ? null
        : DateTime.parse(r['active_on'] as String),
    automatic: r['automatic'] == true,
  );

  final String swimmerId;

  /// The first training day they missed.
  final DateTime missedFrom;

  /// The first day they were inactive.
  final DateTime inactiveOn;

  /// The first day they are active again. Null = inactive now.
  final DateTime? activeOn;

  /// By the "missed too many days" rule, not by hand.
  final bool automatic;

  bool get isOpen => activeOn == null;

  /// Whether [day] is left out of the attendance totals. The same rule as
  /// in_break in the database: while they are inactive, the missed days
  /// that led to it are out too; once they are back, those count again.
  bool leavesOut(DateTime day) => isOpen
      ? !day.isBefore(missedFrom)
      : !day.isBefore(inactiveOn) && day.isBefore(activeOn!);
}

/// Every time a swimmer of a club was inactive.
class ClubBreaks {
  ClubBreaks(Iterable<SwimmerBreak> all) {
    for (final b in all) {
      _bySwimmer.putIfAbsent(b.swimmerId, () => []).add(b);
    }
  }

  final Map<String, List<SwimmerBreak>> _bySwimmer = {};

  /// The break a swimmer is on now, if they are inactive.
  SwimmerBreak? now(String swimmerId) {
    for (final b in _bySwimmer[swimmerId] ?? const <SwimmerBreak>[]) {
      if (b.isOpen) return b;
    }
    return null;
  }

  /// Everyone who is inactive now.
  Set<String> get inactiveIds => {
    for (final id in _bySwimmer.keys)
      if (now(id) != null) id,
  };

  bool leavesOut(String swimmerId, DateTime day) =>
      (_bySwimmer[swimmerId] ?? const []).any((b) => b.leavesOut(day));

  /// Those inactive now whose break had begun by [day]: they aren't listed
  /// in a period that ends then.
  Set<String> inactiveBy(DateTime day) => {
    for (final id in inactiveIds)
      if (now(id)!.leavesOut(day)) id,
  };
}

/// Null when they can't be read (the SQL update hasn't been run).
Future<ClubBreaks?> loadBreaks(String clubId) async {
  try {
    final rows = await selectAllRows(
      () => db
          .from('swimmer_breaks')
          .select('swimmer_id, missed_from, inactive_on, active_on, automatic')
          .eq('club_id', clubId)
          .order('id'),
    );
    return ClubBreaks([for (final r in rows) SwimmerBreak.fromRow(r)]);
  } catch (_) {
    return null;
  }
}

/// Head coach or secretary: only they can change who is inactive, because
/// it also changes the monthly dues.
Future<bool> loadCanSetInactive(String clubId) async {
  try {
    return await db.rpc('can_manage_dues', params: {'p_club_id': clubId}) ==
        true;
  } catch (_) {
    return false;
  }
}

/// Who came to a training or a meet this month: they can't be inactive
/// before the next one. Empty when it can't be read (the database then
/// says no when saving).
Future<Set<String>> loadCameThisMonth(String clubId) async {
  try {
    final ids = await db.rpc(
      'swimmers_came_this_month',
      params: {'p_club_id': clubId},
    );
    return {for (final id in ids as List) id as String};
  } catch (_) {
    return const {};
  }
}

/// Marks swimmers active or inactive from today, after asking.
Future<bool> setSwimmersActive(
  BuildContext context,
  List<Swimmer> swimmers,
  bool active,
) async {
  if (swimmers.isEmpty) return false;
  final one = swimmers.length == 1;
  final name = one ? swimmers.first.firstName : '${swimmers.length} swimmers';
  final yes = await confirm(
    context,
    title: active ? 'Make $name active?' : 'Mark $name inactive?',
    message: active
        ? 'They count in the attendance totals again, and monthly dues are '
              'charged again from ${monthLabel(dateOnly())}.'
        : 'They stay in their group, but are left out of the attendance '
              'totals, and their monthly dues are paused from next month. '
              'They are active again as soon as they are marked at a training '
              'or a meet.',
    yes: active ? 'Make active' : 'Mark inactive',
  );
  if (!yes || !context.mounted) return false;
  return runAction(
    context,
    () async {
      for (final s in swimmers) {
        await db.rpc(
          'set_swimmer_active',
          params: {'p_swimmer_id': s.id, 'p_active': active},
        );
      }
    },
    done:
        '$name ${one ? 'is' : 'are'} ${active ? 'active again' : 'now inactive'}.',
  );
}

/// On a swimmer's page, for coaches: active or inactive. Shows nothing
/// until its SQL update has been run. Coaches who can't change it only see
/// it when the swimmer is inactive.
class ActiveSwitch extends StatefulWidget {
  const ActiveSwitch({super.key, required this.clubId, required this.swimmer});
  final String clubId;
  final Swimmer swimmer;

  @override
  State<ActiveSwitch> createState() => _ActiveSwitchState();
}

class _ActiveSwitchState extends State<ActiveSwitch> {
  ClubBreaks? _breaks;
  bool _canSet = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (breaks, canSet) = await (
      loadBreaks(widget.clubId),
      loadCanSetInactive(widget.clubId),
    ).wait;
    if (!mounted) return;
    setState(() {
      _breaks = breaks;
      _canSet = canSet;
    });
  }

  @override
  Widget build(BuildContext context) {
    final breaks = _breaks;
    if (breaks == null) return const SizedBox.shrink();
    final now = breaks.now(widget.swimmer.id);
    if (now == null && !_canSet) return const SizedBox.shrink();
    return SwitchListTile(
      title: Text(now == null ? 'Active' : 'Inactive'),
      subtitle: Text(
        now == null
            ? 'Switch off to leave them out of the attendance totals and '
                  'pause their dues from next month.'
            : 'Since ${formatDate(now.inactiveOn)}'
                  '${now.automatic ? ', after missing too many trainings' : ''}. '
                  'Not in the attendance totals, and dues are paused. Active '
                  'again as soon as they are marked at a training or a meet.',
      ),
      value: now == null,
      onChanged: _canSet
          ? (v) async {
              final ok = await setSwimmersActive(context, [widget.swimmer], v);
              if (ok && mounted) _load();
            }
          : null,
    );
  }
}
