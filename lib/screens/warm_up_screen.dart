import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../settings/settings_button.dart';
import '../warm_up.dart';
import '../widgets/common.dart';

/// "Pre-swim warm-up" (from a swimmer's Home tab): the moves to do on land
/// before swimming, in a short and a full version, then what to do
/// on meet day.
class WarmUpScreen extends StatefulWidget {
  const WarmUpScreen({super.key});

  @override
  State<WarmUpScreen> createState() => _WarmUpScreenState();
}

class _WarmUpScreenState extends State<WarmUpScreen> {
  bool _full = false;

  @override
  Widget build(BuildContext context) {
    final palette = BrandPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pre-swim warm-up'),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Short, 8 min')),
                  ButtonSegment(value: true, label: Text('Full, 15 min')),
                ],
                selected: {_full},
                onSelectionChanged: (v) => setState(() => _full = v.first),
              ),
              const SizedBox(height: 12),
              Text(warmUpWhen(full: _full)),
              for (final part in warmUpFor(full: _full))
                _section(context, part.title, [
                  for (final m in part.moves) _MoveTile(move: m),
                ]),
              _section(context, 'On meet day', [
                for (final (time, plan) in meetDayPlan)
                  ListTile(title: Text(time), subtitle: Text(plan)),
              ]),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber, color: palette.warning),
                  const SizedBox(width: 12),
                  const Expanded(child: Text(warmUpSafety)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A heading, then a card with [tiles] and a line between them.
Widget _section(BuildContext context, String title, List<Widget> tiles) =>
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 20, 0, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, tile) in tiles.indexed) ...[
                if (i > 0) const Divider(height: 1),
                tile,
              ],
            ],
          ),
        ),
      ],
    );

/// One move: its number, name, amount and what it helps.
class _MoveTile extends StatelessWidget {
  const _MoveTile({required this.move});
  final WarmUpMove move;

  @override
  Widget build(BuildContext context) {
    final palette = BrandPalette.of(context);
    return ListTile(
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: palette.blueTint,
        foregroundColor: palette.text,
        child: Text('${move.number}'),
      ),
      title: Text(move.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            move.amount,
            style: TextStyle(color: palette.text, fontWeight: FontWeight.w600),
          ),
          Text(move.helps),
        ],
      ),
    );
  }
}
