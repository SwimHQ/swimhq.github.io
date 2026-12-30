import 'package:material_ui/material_ui.dart';

import '../club_basics.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/save_page.dart';

/// "Time zone and currency" (from the coach's side menu). The head coach
/// changes them; other coaches can look. Closes with true when saved.
class ClubBasicsScreen extends StatefulWidget {
  const ClubBasicsScreen({
    super.key,
    required this.clubId,
    required this.canEdit,
  });
  final String clubId;
  final bool canEdit;

  @override
  State<ClubBasicsScreen> createState() => _ClubBasicsScreenState();
}

const _title = 'Time zone and currency';

class _ClubBasicsScreenState extends State<ClubBasicsScreen> {
  late Future<ClubBasics> _saved = ClubBasics.setting.load(widget.clubId);

  /// What is picked now; null until something is changed.
  ClubBasics? _picked;
  bool _saving = false;

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => ClubBasics.save(widget.clubId, _picked!),
      done: 'Time zone and currency saved.',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _picked = null;
    });
    if (ok) navigator.pop(true);
  }

  Widget _card(String title, Widget field, String help) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TitledCard(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field,
          const SizedBox(height: 4),
          Text(help, style: quietText(context)),
        ],
      ),
    ),
  );

  Widget _menu(
    String key,
    String value,
    Map<String, String> choices,
    void Function(String) onPick,
  ) => DropdownButton<String>(
    key: ValueKey(key),
    value: value,
    isExpanded: true,
    underline: const SizedBox.shrink(),
    onChanged: widget.canEdit ? (v) => setState(() => onPick(v!)) : null,
    items: [
      // One set in another way is shown by its own name.
      if (!choices.containsKey(value))
        DropdownMenuItem(value: value, child: Text(value)),
      for (final MapEntry(key: v, value: name) in choices.entries)
        DropdownMenuItem(value: v, child: Text(name)),
    ],
  );

  List<Widget> _cards(ClubBasics now) => [
    _card(
      'Time zone',
      _menu(
        'time-zone',
        now.timeZone,
        timeZones,
        (z) => _picked = ClubBasics(timeZone: z, currency: now.currency),
      ),
      'Decides when a new day starts for the club, and when reminders are '
          'sent.',
    ),
    _card(
      'Currency',
      _menu('currency', now.currency, {
        for (final c in currencies) c.code: '${c.name} (${c.symbol.trim()})',
      }, (c) => _picked = ClubBasics(timeZone: now.timeZone, currency: c)),
      'For the monthly dues. Fees keep their number and are not converted, '
          'so check them after a change.',
    ),
    if (!widget.canEdit)
      Text('The head coach can change these.', style: quietText(context)),
  ];

  @override
  Widget build(BuildContext context) => FutureBuilder<ClubBasics>(
    future: _saved,
    builder: (context, snapshot) {
      final saved = snapshot.data;
      if (saved != null && widget.canEdit) {
        return SavePage(
          title: _title,
          changed: _picked != null,
          saving: _saving,
          onSave: _save,
          children: _cards(_picked ?? saved),
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text(_title), actions: const [TopBarEnd()]),
        body: saved == null
            ? LoadState(
                error: snapshot.connectionState == ConnectionState.done
                    ? snapshot.error
                    : null,
                onRetry: () => setState(() {
                  _saved = ClubBasics.setting.load(widget.clubId);
                }),
              )
            : PageWidth(
                maxWidth: 560,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: _cards(saved),
                ),
              ),
      );
    },
  );
}
