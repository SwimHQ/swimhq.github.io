import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';

/// A card listing the club's next birthdays, soonest first.
class UpcomingBirthdaysCard extends StatelessWidget {
  const UpcomingBirthdaysCard({super.key, required this.swimmers, this.today});

  /// The club's swimmers. Swimmers who left are skipped.
  final List<Swimmer> swimmers;

  /// Only set by the tests. Defaults to today.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final day = dateOnly(today);
    final list = upcomingBirthdays(swimmers, today: day);
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                'Upcoming birthdays',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text('No swimmers in the club yet.'),
              ),
            for (final b in list)
              ListTile(
                dense: true,
                leading: Icon(
                  Icons.cake,
                  color: b.date == day ? colors.primary : null,
                ),
                title: Text(b.swimmer.listName),
                subtitle: Text(
                  '${b.date == day ? 'Today' : formatDayShort(b.date)}'
                  '  ·  turns ${b.turning}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
