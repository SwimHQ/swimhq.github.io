import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../warm_up.dart';
import '../widgets/common.dart';

/// The colours of the coach's warm-up poster, which this page copies.
const _navy = Color(0xFF0B2A49);
const _gold = Color(0xFFF2B90F);

/// Each part's background, in the order of [warmUpParts].
const _light = [
  Color(0xFFFBEDBE),
  Color(0xFFD4EBDB),
  Color(0xFFD2E5F6),
  Color(0xFFFAD8CF),
];

/// The same colours, deep enough for white text in dark mode.
const _dark = [
  Color(0xFF453A17),
  Color(0xFF1D4030),
  Color(0xFF1E3D5C),
  Color(0xFF52302A),
];

/// "Pre-swim warm-up" (from a swimmer's Home tab): the moves to do on land
/// before swimming, laid out like the coach's poster. A filled number is
/// in the short version too; an open one is only in the full version.
class WarmUpScreen extends StatelessWidget {
  const WarmUpScreen({super.key, required this.clubName});
  final String clubName;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pre-swim warm-up'),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        maxWidth: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(clubName: clubName),
              for (final (i, part) in warmUpParts.indexed)
                _Part(
                  part: part,
                  fill: (dark ? _dark : _light)[i],
                  ink: dark ? Colors.white : _navy,
                ),
              const _Notes(),
            ],
          ),
        ),
      ),
    );
  }
}

/// The club, the title, and what the filled and open numbers mean.
class _Header extends StatelessWidget {
  const _Header({required this.clubName});
  final String clubName;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      color: _navy,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(clubName, style: text.titleMedium?.copyWith(color: _gold)),
          Text(
            'Dynamic warm-up',
            style: text.headlineMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          const Wrap(
            spacing: 24,
            runSpacing: 4,
            children: [
              _Key(
                filled: true,
                version: 'Short, 8 min:',
                which: 'filled only',
              ),
              _Key(
                filled: false,
                version: 'Full, 15 min:',
                which: 'all 18 moves',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A filled or open circle, and the version it stands for.
class _Key extends StatelessWidget {
  const _Key({
    required this.filled,
    required this.version,
    required this.which,
  });
  final bool filled;
  final String version;
  final String which;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        filled ? Icons.circle : Icons.circle_outlined,
        size: 16,
        color: Colors.white,
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: version,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              TextSpan(text: ' $which'),
            ],
          ),
          style: const TextStyle(color: Colors.white),
        ),
      ),
    ],
  );
}

/// One coloured part with its moves.
class _Part extends StatelessWidget {
  const _Part({required this.part, required this.fill, required this.ink});
  final WarmUpPart part;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    color: fill,
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                part.title,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: ink),
              ),
            ),
            Text('${part.minutes} min', style: TextStyle(color: ink)),
          ],
        ),
        for (final m in part.moves) _MoveRow(move: m, fill: fill, ink: ink),
      ],
    ),
  );
}

/// One move: its number, name and amount.
class _MoveRow extends StatelessWidget {
  const _MoveRow({required this.move, required this.fill, required this.ink});
  final WarmUpMove move;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: move.short ? ink : null,
            border: Border.all(color: ink, width: 2),
          ),
          child: Text(
            '${move.number}',
            textScaler: TextScaler.noScaling,
            semanticsLabel: move.short
                ? '${move.number}'
                : '${move.number}, full version only',
            style: TextStyle(
              fontSize: 12,
              height: 1,
              fontWeight: FontWeight.bold,
              color: move.short ? fill : ink,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            move.name,
            style: TextStyle(
              color: ink,
              fontWeight: move.short ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.3,
          ),
          child: Text(
            move.amount,
            textAlign: TextAlign.end,
            style: TextStyle(color: ink, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

/// When to do which version, and the safety line.
class _Notes extends StatelessWidget {
  const _Notes();

  @override
  Widget build(BuildContext context) => Container(
    color: _navy,
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (time, plan) in warmUpNotes)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    time,
                    style: const TextStyle(
                      color: _gold,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 6,
                  child: Text(
                    plan,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        const Text(warmUpSafety, style: TextStyle(color: Colors.white)),
      ],
    ),
  );
}
