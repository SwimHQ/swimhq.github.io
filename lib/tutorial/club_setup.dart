import 'package:supabase_flutter/supabase_flutter.dart';

import '../models.dart';

/// Which steps a new club's head coach has been through, kept on their
/// account so they can start on a computer and go on with their phone.
class ClubSetup {
  ClubSetup._();

  /// Clubs from before this were already up and running without it.
  static final since = DateTime.utc(2026, 12, 30);

  /// After this long the club is no longer new. So someone who takes over
  /// as head coach later isn't sent through the setup.
  static const newFor = Duration(days: 30);

  /// The four pages of the setup come first, then the tour.
  static const tourStep = 4;
  static const _done = 'done';
  static const _key = 'club_setup';

  /// What was saved since the app opened, in case the account couldn't be
  /// reached: nobody gets stuck in the setup because of that.
  static final Map<String, Object> _here = {};

  static Object? _saved(String clubId, Map<String, dynamic>? account) {
    final all = account?[_key];
    return _here[clubId] ?? (all is Map ? all[clubId] : null);
  }

  /// Whether this head coach still has to set up [club] before using it.
  /// [account] is the metadata of the signed-in account.
  static bool needed(
    Membership club,
    Map<String, dynamic>? account, {
    DateTime? now,
  }) {
    final made = club.createdAt;
    // Not known for a school admin who opens one of their clubs.
    if (!club.isHeadCoach || made == null || made.isBefore(since)) return false;
    if ((now ?? DateTime.now()).difference(made) > newFor) return false;
    return _saved(club.clubId, account) != _done;
  }

  /// The step to go on with, from 0.
  static int step(String clubId, Map<String, dynamic>? account) {
    final saved = _saved(clubId, account);
    return saved is int ? saved.clamp(0, tourStep) : 0;
  }

  static Future<void> saveStep(String clubId, int step) => _save(clubId, step);

  static Future<void> finish(String clubId) => _save(clubId, _done);

  static Future<void> _save(String clubId, Object value) async {
    _here[clubId] = value;
    try {
      final auth = Supabase.instance.client.auth;
      final before = auth.currentUser?.userMetadata?[_key];
      await auth.updateUser(
        UserAttributes(
          data: {
            _key: {if (before is Map) ...before, ..._here},
          },
        ),
      );
    } catch (_) {
      // Still remembered until the app is closed.
    }
  }

  /// For another person on the same phone or computer, and for tests.
  static void forget() => _here.clear();
}
