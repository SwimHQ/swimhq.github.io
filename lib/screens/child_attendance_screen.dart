import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../settings/settings_button.dart';
import '../widgets/common.dart';
import '../widgets/swimmer_attendance.dart';

/// One child's whole season of attendance, with the coaches' notes. Opens
/// from the attendance on a parent's Home tab.
class ChildAttendanceScreen extends StatelessWidget {
  const ChildAttendanceScreen({super.key, required this.swimmer});
  final Swimmer swimmer;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: const [TopBarEnd()],
      title: Text('${swimmer.firstName}\'s attendance'),
    ),
    body: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            SwimmerAttendance(
              swimmerId: swimmer.id,
              recentDays: 3,
              showAll: true,
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: HelpLink.later(
                label: 'How it counts',
                title: 'Attendance',
                message: attendanceRule,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
