import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart' show PageWidth;
import 'coach_tutorial.dart';

/// The list of lessons. Tapping one closes the list and answers with that
/// lesson, for the club's page to run.
class TutorialScreen extends StatelessWidget {
  const TutorialScreen({super.key, required this.lessons, required this.done});
  final List<Lesson> lessons;

  /// The ids of the lessons finished before.
  final Set<String> done;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final finished = lessons.where((l) => done.contains(l.id)).length;
    final next = lessons.where((l) => !done.contains(l.id)).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tutorial'),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            HeroCard(
              title: next == null
                  ? 'You\'ve seen it all'
                  : finished == 0
                  ? 'Learn SwimHQ step by step'
                  : 'Next lesson',
              trailing: '$finished of ${lessons.length} done',
              children: [
                const SizedBox(height: 8),
                Text(
                  next == null
                      ? 'Tap any lesson below to see it again.'
                      : next.title,
                  style: next == null
                      ? null
                      : text.titleLarge?.copyWith(color: BrandColors.white),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Each lesson walks you through the real pages of your own '
                  'club. It only shows you around: nothing gets changed.',
                ),
                if (next != null) ...[
                  const SizedBox(height: 14),
                  HeroButton(
                    icon: Icons.play_arrow,
                    label: finished == 0 ? 'Start' : 'Continue',
                    onPressed: () => Navigator.of(context).pop(next),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: BrandSpacing.xs),
                child: Column(
                  children: [
                    for (final (i, l) in lessons.indexed) ...[
                      if (i > 0)
                        const Divider(height: 1, indent: 16, endIndent: 16),
                      ListTile(
                        leading: Icon(l.icon, color: c.accent),
                        title: Text(l.title),
                        subtitle: Text(l.about),
                        trailing: done.contains(l.id)
                            ? Icon(
                                Icons.check_circle,
                                color: c.success,
                                semanticLabel: 'Done',
                              )
                            : Icon(Icons.chevron_right, color: c.secondaryText),
                        onTap: () => Navigator.of(context).pop(l),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "New here?" at the top of the Team Dashboard, until the first lesson is
/// finished or it is put away.
class TutorialOffer extends StatelessWidget {
  const TutorialOffer({super.key, required this.onStart, required this.onHide});
  final VoidCallback onStart;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TitledCard(
      title: 'New to SwimHQ?',
      icon: Icon(
        Icons.school_outlined,
        size: 22,
        color: BrandPalette.of(context).accent,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 4),
          const Text(
            'Take a short tour of your club\'s pages. You can find it later '
            'in the menu at the top right, under Tutorial.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: onStart,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Show me around'),
              ),
              TextButton(onPressed: onHide, child: const Text('Not now')),
            ],
          ),
        ],
      ),
    ),
  );
}
