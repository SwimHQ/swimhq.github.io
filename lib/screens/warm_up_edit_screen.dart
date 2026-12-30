import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import '../warm_up.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';

/// Where the head coach changes the club's warm-up. Nothing is saved until
/// they tap Save. Closes with true when something was saved.
class WarmUpEditScreen extends StatefulWidget {
  const WarmUpEditScreen({super.key, required this.clubId, required this.own});
  final String clubId;

  /// The club's own warm-up, or null when it still uses the SwimHQ one.
  final WarmUp? own;

  @override
  State<WarmUpEditScreen> createState() => _WarmUpEditScreenState();
}

class _WarmUpEditScreenState extends State<WarmUpEditScreen> {
  late final WarmUp _start = widget.own ?? swimHQWarmUp;
  late final _title = TextEditingController(text: _start.title);
  late final _short = TextEditingController(text: '${_start.shortMinutes}');
  late final _safety = TextEditingController(text: _start.safety);
  late final List<WarmUpPart> _parts = [
    for (final p in _start.parts)
      (title: p.title, minutes: p.minutes, moves: [...p.moves]),
  ];
  late final List<(String, String)> _notes = [..._start.notes];

  bool _changed = false;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _short.dispose();
    _safety.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _changed = true;
  });

  /// The number the first move of part [index] has on the page.
  int _firstNumber(int index) =>
      1 + _parts.take(index).fold(0, (sum, p) => sum + p.moves.length);

  bool get _hasShort {
    final moves = [for (final p in _parts) ...p.moves];
    return moves.any((m) => m.short) && moves.any((m) => !m.short);
  }

  // ---------- Parts and moves ----------

  Future<void> _editPart([int? index]) async {
    final part = index == null ? null : _parts[index];
    final typed = await _ask(
      context,
      title: part == null ? 'Add a part' : 'Change part',
      fields: [
        (label: 'Name, e.g. Open up', text: part?.title ?? '', max: 60),
        (label: 'Minutes', text: '${part?.minutes ?? ''}', max: 3),
      ],
      check: (t) =>
          _minutes(t[1]) == null ? 'The minutes must be from 1 to 120.' : null,
    );
    if (typed == null) return;
    _change(() {
      final changed = (
        title: typed[0],
        minutes: _minutes(typed[1])!,
        moves: part?.moves ?? <WarmUpMove>[],
      );
      index == null ? _parts.add(changed) : _parts[index] = changed;
    });
  }

  Future<void> _removePart(int index) async {
    final part = _parts[index];
    final n = part.moves.length;
    if (n > 0 &&
        !await confirm(
          context,
          title: 'Remove "${part.title}"?',
          message: n == 1 ? 'Its move goes too.' : 'Its $n moves go too.',
          yes: 'Remove',
        )) {
      return;
    }
    if (mounted) _change(() => _parts.removeAt(index));
  }

  void _shiftPart(int index, int by) =>
      _change(() => _parts.insert(index + by, _parts.removeAt(index)));

  Future<void> _editMove(int part, [int? index]) async {
    final result = await showDialog<_MoveResult>(
      context: context,
      builder: (_) => _MoveDialog(
        move: index == null ? null : _parts[part].moves[index],
        part: part,
        partNames: [for (final p in _parts) p.title],
      ),
    );
    if (result == null) return;
    _change(() {
      final move = result.move;
      if (index == null) {
        _parts[result.part].moves.add(move!);
      } else if (move == null) {
        _parts[part].moves.removeAt(index);
      } else if (result.part == part) {
        _parts[part].moves[index] = move;
      } else {
        _parts[part].moves.removeAt(index);
        _parts[result.part].moves.add(move);
      }
    });
  }

  // ---------- Notes ----------

  Future<void> _editNote([int? index]) async {
    final note = index == null ? null : _notes[index];
    final typed = await _ask(
      context,
      title: note == null ? 'Add a note' : 'Change note',
      fields: [
        (
          label: 'When, e.g. Before pool warm-up',
          text: note?.$1 ?? '',
          max: 60,
        ),
        (
          label: 'What to do, e.g. Full version',
          text: note?.$2 ?? '',
          max: 160,
        ),
      ],
      canRemove: note != null,
    );
    if (typed == null) return;
    _change(() {
      if (typed.isEmpty) {
        _notes.removeAt(index!);
      } else if (index == null) {
        _notes.add((typed[0], typed[1]));
      } else {
        _notes[index] = (typed[0], typed[1]);
      }
    });
  }

  // ---------- Save ----------

  /// What still has to be fixed before saving, or null.
  String? get _problem {
    if (_title.text.trim().isEmpty) return 'Give the warm-up a name.';
    if (_parts.isEmpty) return 'Add at least one part.';
    for (final p in _parts) {
      if (p.moves.isEmpty) return 'Add a move to "${p.title}", or remove it.';
    }
    if (_hasShort && _minutes(_short.text) == null) {
      return 'The short version\'s minutes must be from 1 to 120.';
    }
    if (_safety.text.trim().isEmpty) return 'Write a safety line.';
    return null;
  }

  Future<void> _save() async {
    if (_problem case final problem?) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    await _store(
      WarmUp(
        title: _title.text.trim(),
        shortMinutes: _minutes(_short.text) ?? _start.shortMinutes,
        parts: _parts,
        notes: _notes,
        safety: _safety.text.trim(),
      ),
      'Warm-up saved.',
    );
  }

  Future<void> _backToSwimHQ() async {
    final yes = await confirm(
      context,
      title: 'Go back to the SwimHQ warm-up?',
      message: 'Your team\'s own warm-up is deleted.',
      yes: 'Go back',
    );
    if (yes && mounted) await _store(null, 'Your team has the SwimHQ warm-up.');
  }

  Future<void> _store(WarmUp? warmUp, String done) async {
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => saveClubWarmUp(widget.clubId, warmUp),
      done: done,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<bool>(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final leave = await confirm(
          context,
          title: 'Leave without saving?',
          message: 'Your changes to the warm-up will be lost.',
          yes: 'Leave',
        );
        if (leave) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: const Text('Edit warm-up'),
          actions: const [TopBarEnd()],
        ),
        bottomNavigationBar: SafeArea(
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(tapHeight),
                  ),
                  onPressed: _changed && !_saving ? _save : null,
                  child: Text(_saving ? 'Saving...' : 'Save'),
                ),
              ),
            ),
          ),
        ),
        body: PageWidth(
          maxWidth: 560,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              TextField(
                controller: _title,
                maxLength: 60,
                decoration: const InputDecoration(
                  labelText: 'Name of the warm-up',
                  counterText: '',
                ),
                onChanged: (_) => _change(() {}),
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < _parts.length; i++) ...[
                _partCard(i),
                const SizedBox(height: 12),
              ],
              if (_parts.length < 12)
                OutlinedButton.icon(
                  onPressed: _editPart,
                  icon: const Icon(Icons.add),
                  label: const Text('Add a part'),
                ),
              if (_hasShort) ...[
                const SizedBox(height: 20),
                TextField(
                  controller: _short,
                  maxLength: 3,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Minutes for the short version',
                    counterText: '',
                  ),
                  onChanged: (_) => _change(() {}),
                ),
              ],
              const SizedBox(height: 16),
              _notesCard(),
              const SizedBox(height: 16),
              TextField(
                controller: _safety,
                maxLength: 400,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Safety line',
                  counterText: '',
                ),
                onChanged: (_) => _change(() {}),
              ),
              if (widget.own != null) ...[
                const SizedBox(height: 16),
                TextButton(
                  onPressed: _saving ? null : _backToSwimHQ,
                  child: const Text('Go back to the SwimHQ warm-up'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _partCard(int i) {
    final part = _parts[i];
    final first = _firstNumber(i);
    return TitledCard(
      title: part.title,
      action: PopupMenuButton<VoidCallback>(
        tooltip: 'Change ${part.title}',
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: () => _editPart(i),
            child: const Text('Change name or minutes'),
          ),
          if (i > 0)
            PopupMenuItem(
              value: () => _shiftPart(i, -1),
              child: const Text('Move up'),
            ),
          if (i < _parts.length - 1)
            PopupMenuItem(
              value: () => _shiftPart(i, 1),
              child: const Text('Move down'),
            ),
          PopupMenuItem(
            value: () => _removePart(i),
            child: const Text('Remove part'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${part.minutes} min', style: quietText(context)),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: part.moves.length,
            onReorderItem: (from, to) =>
                _change(() => part.moves.insert(to, part.moves.removeAt(from))),
            itemBuilder: (context, j) {
              final m = part.moves[j];
              return ListTile(
                key: ObjectKey(m),
                contentPadding: EdgeInsets.zero,
                title: Text('${first + j}. ${m.name}'),
                subtitle: Text(
                  '${m.amount}  ·  ${m.short ? 'Short and full' : 'Full only'}',
                ),
                trailing: ReorderableDragStartListener(
                  index: j,
                  child: const Tooltip(
                    message: 'Drag to change the order',
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.drag_handle),
                    ),
                  ),
                ),
                onTap: () => _editMove(i, j),
              );
            },
          ),
          if (part.moves.length < 30)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _editMove(i),
                icon: const Icon(Icons.add),
                label: const Text('Add a move'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _notesCard() => TitledCard(
    title: 'Notes at the bottom',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'If a note names a move by its number, check it after you change '
          'the order.',
          style: quietText(context),
        ),
        for (final (i, (time, plan)) in _notes.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(time),
            subtitle: Text(plan),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _editNote(i),
          ),
        if (_notes.length < 12)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _editNote,
              icon: const Icon(Icons.add),
              label: const Text('Add a note'),
            ),
          ),
      ],
    ),
  );
}

/// Whole minutes from 1 to 120, or null.
int? _minutes(String text) {
  final n = int.tryParse(text.trim());
  return n != null && n >= 1 && n <= 120 ? n : null;
}

typedef _Field = ({String label, String text, int max});

/// Asks for a few texts, all needed. Gives back what was typed, an empty
/// list for Remove, or null for Cancel.
Future<List<String>?> _ask(
  BuildContext context, {
  required String title,
  required List<_Field> fields,
  String? Function(List<String> typed)? check,
  bool canRemove = false,
}) => showDialog<List<String>>(
  context: context,
  builder: (_) => _AskDialog(
    title: title,
    fields: fields,
    check: check,
    canRemove: canRemove,
  ),
);

class _AskDialog extends StatefulWidget {
  const _AskDialog({
    required this.title,
    required this.fields,
    required this.check,
    required this.canRemove,
  });
  final String title;
  final List<_Field> fields;
  final String? Function(List<String> typed)? check;
  final bool canRemove;

  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  late final _boxes = [
    for (final f in widget.fields) TextEditingController(text: f.text),
  ];
  String? _error;

  @override
  void dispose() {
    for (final b in _boxes) {
      b.dispose();
    }
    super.dispose();
  }

  void _done() {
    final typed = [for (final b in _boxes) b.text.trim()];
    final error = typed.contains('')
        ? 'Fill in both boxes.'
        : widget.check?.call(typed);
    if (error != null) {
      setState(() => _error = error);
    } else {
      Navigator.pop(context, typed);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, f) in widget.fields.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            TextField(
              controller: _boxes[i],
              maxLength: f.max,
              decoration: InputDecoration(labelText: f.label, counterText: ''),
            ),
          ],
          if (_error case final error?) _ErrorLine(error),
        ],
      ),
    ),
    actions: [
      if (widget.canRemove)
        TextButton(
          onPressed: () => Navigator.pop(context, <String>[]),
          child: const Text('Remove'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _done, child: const Text('Done')),
    ],
  );
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.error);
  final String error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(
      error,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

/// The move (null to remove it) and the part it goes in.
typedef _MoveResult = ({WarmUpMove? move, int part});

class _MoveDialog extends StatefulWidget {
  const _MoveDialog({
    required this.move,
    required this.part,
    required this.partNames,
  });
  final WarmUpMove? move;
  final int part;
  final List<String> partNames;

  @override
  State<_MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends State<_MoveDialog> {
  late final _name = TextEditingController(text: widget.move?.name ?? '');
  late final _amount = TextEditingController(text: widget.move?.amount ?? '');
  late bool _short = widget.move?.short ?? false;
  late int _part = widget.part;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    final amount = _amount.text.trim();
    if (name.isEmpty || amount.isEmpty) {
      setState(() => _error = 'Fill in both boxes.');
      return;
    }
    Navigator.pop(context, (
      move: WarmUpMove(name, amount, short: _short),
      part: _part,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.move == null ? 'Add a move' : 'Change move'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            maxLength: 120,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Move, e.g. Arm circles',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            maxLength: 40,
            decoration: const InputDecoration(
              labelText: 'How much, e.g. 10 each way',
              counterText: '',
            ),
          ),
          if (widget.move != null && widget.partNames.length > 1) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _part,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Part'),
              items: [
                for (final (i, name) in widget.partNames.indexed)
                  DropdownMenuItem(
                    value: i,
                    child: Text(name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _part = v ?? _part),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('In the short version too'),
            value: _short,
            onChanged: (v) => setState(() => _short = v),
          ),
          if (_error case final error?) _ErrorLine(error),
        ],
      ),
    ),
    actions: [
      if (widget.move != null)
        TextButton(
          onPressed: () =>
              Navigator.pop(context, (move: null, part: widget.part)),
          child: const Text('Remove'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _done, child: const Text('Done')),
    ],
  );
}
