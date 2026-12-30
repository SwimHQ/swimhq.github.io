import 'package:material_ui/material_ui.dart';

import '../club_extras.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/save_page.dart';

/// "Fun extras" (from the coach's side menu). The head coach turns them on
/// or off; other coaches can look. Closes with true when saved.
class ClubExtrasScreen extends StatefulWidget {
  const ClubExtrasScreen({
    super.key,
    required this.clubId,
    required this.canEdit,
  });
  final String clubId;
  final bool canEdit;

  @override
  State<ClubExtrasScreen> createState() => _ClubExtrasScreenState();
}

const _title = 'Fun extras';

class _ClubExtrasScreenState extends State<ClubExtrasScreen> {
  late Future<ClubExtras> _saved = ClubExtras.setting.load(widget.clubId);

  /// What is picked now; null until something is changed.
  ClubExtras? _picked;
  bool _saving = false;

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => ClubExtras.save(widget.clubId, _picked!),
      done: 'Fun extras saved.',
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _picked = null;
    });
    if (ok) navigator.pop(true);
  }

  List<Widget> _switches(ClubExtras now) {
    void pick({bool? streaks, bool? highFives, bool? leaderboards}) => setState(
      () => _picked = ClubExtras(
        streaks: streaks ?? now.streaks,
        highFives: highFives ?? now.highFives,
        leaderboards: leaderboards ?? now.leaderboards,
      ),
    );
    return [
      Card(
        margin: EdgeInsets.zero,
        child: Column(
          children: [
            SwitchListTile(
              title: const Text('Fire streaks'),
              subtitle: const Text(
                'A swimmer\'s name catches fire when they come to training on '
                'time, day after day.',
              ),
              value: now.streaks,
              onChanged: widget.canEdit ? (on) => pick(streaks: on) : null,
            ),
            const Divider(height: 1),
            SwitchListTile(
              title: const Text('High fives'),
              subtitle: const Text(
                'Swimmers can give a teammate\'s new best time a clap or a '
                'fire. The new best times still show when this is off.',
              ),
              value: now.highFives,
              onChanged: widget.canEdit ? (on) => pick(highFives: on) : null,
            ),
            const Divider(height: 1),
            SwitchListTile(
              title: const Text('Leaderboards for families'),
              subtitle: const Text(
                'Swimmers and parents see the best attendance and most '
                'improved swimmers. Coaches always see them.',
              ),
              value: now.leaderboards,
              onChanged: widget.canEdit ? (on) => pick(leaderboards: on) : null,
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Text(
        widget.canEdit
            ? 'Nothing is deleted when you turn one off. You can turn it back '
                  'on any time.'
            : 'The head coach can change these.',
        style: quietText(context),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ClubExtras>(
    future: _saved,
    builder: (context, snapshot) {
      final saved = snapshot.data;
      if (saved != null && widget.canEdit) {
        return SavePage(
          title: _title,
          changed: _picked != null,
          saving: _saving,
          onSave: _save,
          children: _switches(_picked ?? saved),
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
                  _saved = ClubExtras.setting.load(widget.clubId);
                }),
              )
            : PageWidth(
                maxWidth: 560,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: _switches(saved),
                ),
              ),
      );
    },
  );
}
