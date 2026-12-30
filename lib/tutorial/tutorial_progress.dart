import 'package:shared_preferences/shared_preferences.dart';

/// Which lessons someone finished, remembered on this phone or computer.
class TutorialProgress {
  TutorialProgress(this._who);

  /// The signed-in person: coaches may share a computer.
  final String _who;

  String get _doneKey => 'tutorial_done_$_who';
  String get _hideKey => 'tutorial_hide_$_who';

  Set<String> done = {};

  /// Whether to show "New here?" on the dashboard: until the first lesson
  /// is finished or they said Not now. False when nothing can be
  /// remembered, or it would come back every time.
  bool offer = false;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      done = {...?prefs.getStringList(_doneKey)};
      offer = done.isEmpty && prefs.getBool(_hideKey) != true;
    } catch (_) {
      offer = false;
    }
  }

  Future<void> finish(String lesson) async {
    done.add(lesson);
    offer = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_doneKey, done.toList());
    } catch (_) {
      // Still ticked until the app is closed.
    }
  }

  Future<void> hideOffer() async {
    offer = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_hideKey, true);
    } catch (_) {
      // Hidden until the app is closed.
    }
  }
}
