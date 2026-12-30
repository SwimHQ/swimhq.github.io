import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'logic.dart';

/// The month it is, counted up so that every month has its own number. A
/// club's season can start on the 1st of any month. [SeasonWatch] moves
/// it on.
final currentMonth = ValueNotifier<int>(monthNumber());

int monthNumber() {
  final d = dateOnly();
  return d.year * 12 + d.month;
}

/// How long until the next day starts (never zero).
Duration untilTomorrow(DateTime now) =>
    DateTime(now.year, now.month, now.day + 1).difference(now) +
    const Duration(seconds: 1);

/// Notices when a new month starts while the app is open: at midnight, and
/// when someone comes back to an app left open in the background (phones
/// stop its timers). Wraps the whole app.
class SeasonWatch extends StatefulWidget {
  const SeasonWatch({super.key, required this.child});
  final Widget child;

  @override
  State<SeasonWatch> createState() => _SeasonWatchState();
}

class _SeasonWatchState extends State<SeasonWatch> {
  late final AppLifecycleListener _lifecycle;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _check);
    _waitForMidnight();
  }

  void _waitForMidnight() {
    _midnight?.cancel();
    _midnight = Timer(untilTomorrow(DateTime.now()), _check);
  }

  void _check() {
    currentMonth.value = monthNumber();
    _waitForMidnight();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// For anything that shows season totals: loads them again when a new month,
/// and so maybe a new season, starts, so last season's points and attendance don't stay on
/// screen. Last season's records are still saved.
mixin NewSeasonReload<T extends StatefulWidget> on State<T> {
  /// Load the numbers again (this is called inside setState).
  void loadNewSeason();

  void _onNewSeason() => setState(() {
    loadNewSeason();
  });

  @override
  void initState() {
    super.initState();
    currentMonth.addListener(_onNewSeason);
  }

  @override
  void dispose() {
    currentMonth.removeListener(_onNewSeason);
    super.dispose();
  }
}
