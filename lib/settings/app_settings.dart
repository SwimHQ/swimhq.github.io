import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Choices remembered on this phone or computer (not in the account), so
/// they also apply before signing in.
abstract final class AppSettings {
  /// web/index.html reads this too (as "flutter.dark_mode"), so the
  /// loading screen is dark as well. Rename both together.
  static const _darkKey = 'dark_mode';

  /// Whether dark mode is on. Off until someone turns it on.
  static final darkMode = ValueNotifier<bool>(false);

  static const _planKey = 'plan_on_today';

  /// Whether the coach's Today card also shows the training plan.
  static final planOnToday = ValueNotifier<bool>(false);

  /// Reads the saved choices. Called once, before the app first shows.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      darkMode.value = prefs.getBool(_darkKey) ?? false;
      planOnToday.value = prefs.getBool(_planKey) ?? false;
    } catch (_) {
      // Storage is blocked (some private windows): start in light mode.
    }
  }

  /// Switches at once, then remembers the choice.
  static Future<void> setDarkMode(bool on) => _set(darkMode, _darkKey, on);
  static Future<void> setPlanOnToday(bool on) =>
      _set(planOnToday, _planKey, on);

  static Future<void> _set(
    ValueNotifier<bool> setting,
    String key,
    bool on,
  ) async {
    setting.value = on;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, on);
    } catch (_) {
      // Still applies until the app is closed.
    }
  }
}
