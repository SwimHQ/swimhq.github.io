import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'logic.dart';

/// The season the app is showing: the year, since a season runs from
/// 1 January to 31 December. [SeasonWatch] moves it on at New Year.
final currentSeason = ValueNotifier<int>(dateOnly().year);

/// How long until the next day starts (never zero).
Duration untilTomorrow(DateTime now) =>
    DateTime(now.year, now.month, now.day + 1).difference(now) +
    const Duration(seconds: 1);

/// Notices when a new year starts while the app is open: at midnight, and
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
    currentSeason.value = dateOnly().year;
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

/// For anything that shows season totals: loads them again when a new
/// season starts, so last year's points and attendance don't stay on
/// screen. Last year's records are still saved.
mixin NewSeasonReload<T extends StatefulWidget> on State<T> {
  /// Load the numbers again (this is called inside setState).
  void loadNewSeason();

  void _onNewSeason() => setState(() {
    loadNewSeason();
  });

  @override
  void initState() {
    super.initState();
    currentSeason.addListener(_onNewSeason);
  }

  @override
  void dispose() {
    currentSeason.removeListener(_onNewSeason);
    super.dispose();
  }
}
