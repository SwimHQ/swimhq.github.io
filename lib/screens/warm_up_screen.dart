import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../warm_up.dart';
import '../widgets/common.dart';
import 'warm_up_edit_screen.dart';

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

/// "Pre-swim warm-up" (from a swimmer's Home tab or the coach's side menu):
/// the moves to do on land before swimming, laid out like the coach's
/// poster. A filled number is in the short version too; an open one is only
/// in the full version.
class WarmUpScreen extends StatefulWidget {
  const WarmUpScreen({
    super.key,
    required this.clubId,
    required this.clubName,
    this.canEdit = false,
    this.coachView = false,
    this.loaded,
  });
  final String clubId;
  final String clubName;

  /// The head coach: can change the warm-up.
  final bool canEdit;

  /// Opened by a coach: says who sees it and who can change it.
  final bool coachView;

  /// The warm-up, when it has already been read.
  final WarmUp? loaded;

  @override
  State<WarmUpScreen> createState() => _WarmUpScreenState();
}

class _WarmUpScreenState extends State<WarmUpScreen> {
  late Future<WarmUp?> _own = widget.loaded == null
      ? loadClubWarmUp(widget.clubId)
      : Future.value(widget.loaded);

  void _reload() => setState(() {
    _own = loadClubWarmUp(widget.clubId);
  });

  Future<void> _edit(WarmUp? own) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => WarmUpEditScreen(clubId: widget.clubId, own: own),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Pre-swim warm-up'),
      actions: const [TopBarEnd()],
    ),
    body: PageWidth(
      maxWidth: 560,
      child: FutureBuilder<WarmUp?>(
        future: _own,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done ||
              snapshot.hasError) {
            return LoadState(
              error: snapshot.connectionState == ConnectionState.done
                  ? snapshot.error
                  : null,
              onRetry: _reload,
            );
          }
          final own = snapshot.data;
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.coachView)
                  _CoachBar(
                    isSetUp: own != null,
                    onEdit: widget.canEdit ? () => _edit(own) : null,
                  ),
                if (own != null)
                  _Poster(clubName: widget.clubName, warmUp: own)
                else if (!widget.coachView)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('$noWarmUpTitle $noWarmUpText'),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// Above the poster, for coaches only.
class _CoachBar extends StatelessWidget {
  const _CoachBar({required this.isSetUp, required this.onEdit});
  final bool isSetUp;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isSetUp
              ? 'Swimmers open this from their Home page.'
              : 'Your team has no warm-up yet. Swimmers who tap it on their '
                    'Home page are told to check back soon.',
        ),
        if (onEdit == null) ...[
          const SizedBox(height: 4),
          Text('The head coach can ${isSetUp ? 'change it' : 'set it up'}.'),
        ],
        if (onEdit != null) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined),
            label: Text(isSetUp ? 'Edit' : 'Set up the warm-up'),
          ),
        ],
      ],
    ),
  );
}

/// The whole warm-up.
class _Poster extends StatelessWidget {
  const _Poster({required this.clubName, required this.warmUp});
  final String clubName;
  final WarmUp warmUp;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    var first = 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(clubName: clubName, warmUp: warmUp),
        for (final (i, part) in warmUp.parts.indexed)
          _Part(
            part: part,
            firstNumber: (first += part.moves.length) - part.moves.length,
            // The colours start over after the fourth part.
            fill: (dark ? _dark : _light)[i % _light.length],
            ink: dark ? Colors.white : _navy,
            circles: warmUp.hasShort,
          ),
        _Notes(warmUp: warmUp),
      ],
    );
  }
}

/// The club, the title, and what the filled and open numbers mean.
class _Header extends StatelessWidget {
  const _Header({required this.clubName, required this.warmUp});
  final String clubName;
  final WarmUp warmUp;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final n = warmUp.moves.length;
    return Container(
      color: _navy,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(clubName, style: text.titleMedium?.copyWith(color: _gold)),
          Text(
            warmUp.title,
            style: text.headlineMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          if (warmUp.hasShort)
            Wrap(
              spacing: 24,
              runSpacing: 4,
              children: [
                _Key(
                  filled: true,
                  version: 'Short, ${warmUp.shortMinutes} min:',
                  which: 'filled only',
                ),
                _Key(
                  filled: false,
                  version: 'Full, ${warmUp.fullMinutes} min:',
                  which: 'all $n moves',
                ),
              ],
            )
          else
            Text(
              '${warmUp.fullMinutes} min, $n move${n == 1 ? '' : 's'}',
              style: const TextStyle(color: Colors.white),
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
  const _Part({
    required this.part,
    required this.firstNumber,
    required this.fill,
    required this.ink,
    required this.circles,
  });
  final WarmUpPart part;

  /// The number of its first move; the moves are counted through all parts.
  final int firstNumber;

  /// False when there is only one version: every circle is then filled.
  final bool circles;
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
        for (final (i, m) in part.moves.indexed)
          _MoveRow(
            number: firstNumber + i,
            move: m,
            filled: m.short || !circles,
            fill: fill,
            ink: ink,
          ),
      ],
    ),
  );
}

/// One move: its number, name and amount.
class _MoveRow extends StatelessWidget {
  const _MoveRow({
    required this.number,
    required this.move,
    required this.filled,
    required this.fill,
    required this.ink,
  });
  final int number;
  final bool filled;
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
            color: filled ? ink : null,
            border: Border.all(color: ink, width: 2),
          ),
          child: Text(
            '$number',
            textScaler: TextScaler.noScaling,
            semanticsLabel: filled ? '$number' : '$number, full version only',
            style: TextStyle(
              fontSize: 12,
              height: 1,
              fontWeight: FontWeight.bold,
              color: filled ? fill : ink,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            move.name,
            style: TextStyle(
              color: ink,
              fontWeight: filled ? FontWeight.bold : FontWeight.normal,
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
  const _Notes({required this.warmUp});
  final WarmUp warmUp;

  @override
  Widget build(BuildContext context) => Container(
    color: _navy,
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (time, plan) in warmUp.notes)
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
        if (warmUp.safety.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(warmUp.safety, style: const TextStyle(color: Colors.white)),
        ],
      ],
    ),
  );
}
