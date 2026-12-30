import '../club_logo/club_logo.dart';
import '../notifications/push_setup.dart';
import '../tutorial/club_setup.dart';
import '../widgets/common.dart' show db;

/// Signs out on this device.
Future<void> signOutHere() async {
  // This device stops getting your notifications.
  await forgetThisDevice();
  await db.auth.signOut();
  ClubLogos.reset();
  ClubSetup.forget();
}
