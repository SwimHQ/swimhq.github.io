import 'package:material_ui/material_ui.dart';

import '../logic.dart';
import '../models.dart';
import 'common.dart';

/// A card listing the club's next birthdays, soonest first.
class UpcomingBirthdaysCard extends StatelessWidget {
  const UpcomingBirthdaysCard({
    super.key,
    required this.swimmers,
    this.coaches = const [],
    this.today,
    this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 8),
  });

  /// Space around the card.
  final EdgeInsetsGeometry margin;

  /// The club's swimmers. Swimmers who left are skipped.
  final List<Swimmer> swimmers;

  /// The club's coaches who have added their birthday.
  final List<CoachBirthday> coaches;

  /// Only set by the tests. Defaults to today.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final day = dateOnly(today);
    final list = upcomingBirthdays(swimmers, coaches: coaches, today: day);
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: margin,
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
                title: Text(b.coach ? '${b.name} (Coach)' : b.name),
                // Coaches' ages are left off; swimmers show the age they turn.
                subtitle: Text(
                  b.coach
                      ? (b.date == day ? 'Today' : formatDayShort(b.date))
                      : '${b.date == day ? 'Today' : formatDayShort(b.date)}'
                            '  ·  turns ${b.turning}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The birthdays card for a swimmer's home page: loads the club's active
/// swimmers (teammates can see each other) and shows the next ones.
class ClubBirthdays extends StatefulWidget {
  const ClubBirthdays({super.key, required this.clubId});
  final String clubId;

  @override
  State<ClubBirthdays> createState() => _ClubBirthdaysState();
}

class _ClubBirthdaysState extends State<ClubBirthdays> {
  late Future<List<Swimmer>> _swimmers = _load();

  Future<List<Swimmer>> _load() async {
    final rows = await db
        .from('swimmers')
        .select(swimmerColumns)
        .eq('club_id', widget.clubId)
        .eq('status', 'active');
    return [for (final r in rows) Swimmer.fromRow(r)];
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Swimmer>>(
      future: _swimmers,
      builder: (context, snapshot) {
        final swimmers = snapshot.data;
        if (swimmers == null) {
          return LoadState(
            error: snapshot.error,
            onRetry: () => setState(() => _swimmers = _load()),
          );
        }
        return UpcomingBirthdaysCard(
          swimmers: swimmers,
          margin: EdgeInsets.zero,
        );
      },
    );
  }
}
