/// The settings of the club on screen that change how its numbers are
/// counted, wherever they are shown.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'attendance_rules.dart';
import 'club_basics.dart';
import 'club_extras.dart';
import 'season_rules.dart';
import 'widgets/common.dart' show db;

/// One such setting: a table with one row for each club that changed it.
class ClubSetting<T> {
  ClubSetting(
    this.table, {
    this.key = 'club_id',
    required this.standard,
    required this.fromRow,
  });
  final String table;

  /// The column with the club's id.
  final String key;

  /// What every club starts with.
  final T standard;
  final T Function(Map<String, dynamic> row) fromRow;

  final Map<String, T> _known = {};
  final Map<String, Future<T>> _loading = {};

  /// The setting of the club on screen. The usual one until it is read:
  /// screens that count wait for [OpenClub.ready] first.
  T get shown => _known[OpenClub.id] ?? standard;

  /// Reads a club's setting (once, when several screens ask together).
  Future<T> load(String clubId) =>
      _loading[clubId] ??= _read(clubId).whenComplete(() {
        _loading.remove(clubId);
      });

  Future<T> _read(String clubId) async {
    try {
      final rows = await db.from(table).select().eq(key, clubId);
      return _known[clubId] = rows.isEmpty ? standard : fromRow(rows.first);
    } on PostgrestException catch (e) {
      // The SQL update hasn't been run yet.
      if (e.code == 'PGRST205' || e.code == '42P01') {
        return _known[clubId] = standard;
      }
      rethrow;
    }
  }

  /// A coach just saved it.
  void saved(String clubId, T value) => _known[clubId] = value;
}

/// Which club's screens are open.
abstract final class OpenClub {
  static final List<String> _open = [];
  static final List<ClubSetting> _settings = [
    AttendanceRules.setting,
    SeasonRules.setting,
    ClubExtras.setting,
    ClubBasics.setting,
  ];

  static String? get id => _open.lastOrNull;

  /// A club's screens opened: its settings are used until [leave].
  static void enter(String clubId) {
    _open.add(clubId);
    for (final s in _settings) {
      s._known.remove(clubId); // read it again, a coach may have changed it
    }
  }

  static void leave(String clubId) {
    final i = _open.lastIndexOf(clubId);
    if (i >= 0) _open.removeAt(i);
  }

  /// Waits until the settings of the club on screen are read.
  static Future<void> ready() async {
    final club = id;
    if (club == null) return;
    await Future.wait([
      for (final s in _settings)
        if (!s._known.containsKey(club)) s.load(club),
    ]);
  }
}
