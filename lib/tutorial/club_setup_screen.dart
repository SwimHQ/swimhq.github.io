import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../club_logo/club_logo.dart';
import '../models.dart';
import '../screens/club_tab.dart' show TeamNamesField, splitTeamNames;
import '../screens/groups_screen.dart' show ClubData, addSwimmer;
import '../screens/import_results_screen.dart' show uploadHytekResults;
import '../screens/invite_dialog.dart';
import '../screens/join_links_screen.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';

/// The first things to do in a new club, one page at a time: its name and
/// short name, swimmers, best times from Hy-Tek, then coaches and parents.
/// Unlike the tour, what is added here is real.
///
/// A new club's head coach sees this instead of the club until they reach
/// the end. Everyone else can open it from the Tutorial list.
class ClubSetupScreen extends StatefulWidget {
  const ClubSetupScreen({
    super.key,
    required this.club,
    this.startStep = 0,
    this.onStep,
    required this.onDone,
    this.lastButton = 'Finish',
  });
  final Membership club;
  final int startStep;

  /// Called with the step they are on now, to go on there next time.
  final ValueChanged<int>? onStep;

  /// Called at the end, with the club's name, which may be a new one.
  final ValueChanged<String> onDone;
  final String lastButton;

  @override
  State<ClubSetupScreen> createState() => _ClubSetupScreenState();
}

class _ClubSetupScreenState extends State<ClubSetupScreen> {
  static const _titles = [
    'Your club',
    'Add your swimmers',
    'Bring in best times from Hy-Tek',
    'Invite coaches and parents',
  ];

  late int _step = widget.startStep.clamp(0, _titles.length - 1);
  final _scroll = ScrollController();

  late String _clubName = widget.club.clubName;
  late final _name = TextEditingController(text: _clubName);
  final _short = TextEditingController();
  String _savedShort = '';
  bool _loaded = false;
  bool _failed = false;
  bool _saving = false;
  String? _nameError;
  String? _shortError;
  bool _hasLogo = false;
  int? _swimmers;

  String get _clubId => widget.club.clubId;

  /// Once SwimHQ approved the club under a name, it stays.
  bool get _canRename => widget.club.isPending;

  /// The club under the name it has now.
  Membership get _club => widget.club.renamed(_clubName);

  @override
  void initState() {
    super.initState();
    _load();
    _count();
  }

  @override
  void dispose() {
    _name.dispose();
    _short.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final row = await db
          .from('clubs')
          .select('name, team_names')
          .eq('id', _clubId)
          .single();
      final logo = await ClubLogos.load(_clubId);
      if (!mounted) return;
      setState(() {
        _clubName = row['name'] as String? ?? _clubName;
        _name.text = _clubName;
        _savedShort = ((row['team_names'] as List?) ?? const []).join(', ');
        _short.text = _savedShort;
        _hasLogo = logo != null;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _count() async {
    try {
      final data = await ClubData.load(_clubId);
      if (mounted) setState(() => _swimmers = data.swimmers.length);
    } catch (_) {
      // The page works without the number.
    }
  }

  void _go(int step) {
    setState(() => _step = step);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    widget.onStep?.call(step);
  }

  Future<void> _next() async {
    if (_saving) return;
    if (_step == 0) {
      setState(() => _saving = true);
      final ok = await _saveClub();
      if (!mounted) return;
      setState(() => _saving = false);
      if (!ok) return;
    }
    if (_step == _titles.length - 1) {
      widget.onDone(_clubName);
    } else {
      _go(_step + 1);
    }
  }

  /// Saves the name and short name when they changed. Both are needed.
  Future<bool> _saveClub() async {
    final name = _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final short = splitTeamNames(_short.text);
    setState(() {
      _nameError = name.isEmpty ? 'Type your club\'s name' : null;
      _shortError = short.isEmpty ? 'Type your team\'s short name' : null;
    });
    if (_nameError != null || _shortError != null) return false;
    if (_canRename && name != _clubName) {
      var taken = false;
      final ok = await runAction(context, () async {
        try {
          await db.from('clubs').update({'name': name}).eq('id', _clubId);
        } catch (e) {
          if (!'$e'.contains('23505')) rethrow;
          taken = true;
        }
      });
      if (!mounted) return false;
      if (taken) {
        setState(() => _nameError = 'Another club already uses this name');
      }
      if (!ok || taken) return false;
      _clubName = name;
    }
    if (short.join(', ') != _savedShort) {
      final ok = await runAction(
        context,
        () => db.rpc(
          'set_club_team_names',
          params: {'p_club_id': _clubId, 'p_names': short},
        ),
      );
      if (!ok || !mounted) return false;
      _savedShort = short.join(', ');
    }
    return true;
  }

  Future<void> _pickLogo() async {
    try {
      final png = await ClubLogos.pickAndShrink();
      if (png == null || !mounted) return;
      final ok = await runAction(
        context,
        () => ClubLogos.save(_clubId, png),
        done: 'Logo saved.',
      );
      if (ok && mounted) setState(() => _hasLogo = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _addSwimmer() async {
    final ClubData data;
    try {
      data = await ClubData.load(_clubId);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Check your connection and try again.')),
        );
      }
      return;
    }
    if (!mounted) return;
    if (await addSwimmer(context, club: _club, groups: data.activeGroups)) {
      await _count();
    }
  }

  Future<void> _upload() async {
    await uploadHytekResults(context, _club);
    if (mounted) await _count();
  }

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final waiting = _step == 0 && !_loaded;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Set up your club'),
        actions: const [TopBarEnd()],
      ),
      body: PageWidth(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Text(
              'Step ${_step + 1} of ${_titles.length}',
              style: quietText(context),
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: (_step + 1) / _titles.length,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              semanticsLabel: 'Setup progress',
            ),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(_titles[_step], style: text.headlineSmall),
            ),
            const SizedBox(height: 8),
            ...switch (_step) {
              0 => _clubPage(),
              1 => _swimmersPage(),
              2 => _hytekPage(),
              _ => _invitePage(),
            },
          ],
        ),
      ),
      bottomNavigationBar: Material(
        color: c.surface,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(height: 1),
              PageWidth(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (_step == 0)
                        const SizedBox.shrink()
                      else
                        TextButton(
                          onPressed: () => _go(_step - 1),
                          child: const Text('Back'),
                        ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(96, tapHeight),
                        ),
                        onPressed: waiting || _saving ? null : _next,
                        child: Text(
                          _step == _titles.length - 1
                              ? widget.lastButton
                              : 'Next',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _clubPage() {
    if (_failed) {
      return [
        const Text('Could not load your club. Check your connection.'),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: _load, child: const Text('Try again')),
      ];
    }
    if (!_loaded) {
      return const [
        Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    return [
      const Text(
        'Parents, swimmers and coaches see this name in the app and on '
        'reports.',
      ),
      const SizedBox(height: 16),
      _Section(
        title: 'Name and short name',
        children: [
          TextField(
            controller: _name,
            enabled: _canRename,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Club Name',
              errorText: _nameError,
            ),
          ),
          const SizedBox(height: 16),
          TeamNamesField(controller: _short, errorText: _shortError),
          const SizedBox(height: 12),
          const Text(
            'Type the short name exactly as Hy-Tek prints it beside your '
            'swimmers. SwimHQ uses it to find them in meet programs and '
            'results.',
          ),
        ],
      ),
      if (ClubLogos.canPick) ...[
        const SizedBox(height: 16),
        _Section(
          title: 'Club logo (optional)',
          children: [
            Text(
              _hasLogo
                  ? 'Your logo is saved. It shows at the top of the app and '
                        'on your reports.'
                  : 'A JPG or PNG. It shows at the top of the app and on '
                        'your reports.',
            ),
            const SizedBox(height: 12),
            _Button(
              icon: Icons.image_outlined,
              label: _hasLogo ? 'Change logo' : 'Upload logo',
              onPressed: _pickLogo,
            ),
          ],
        ),
      ],
    ];
  }

  Widget _counted() => switch (_swimmers) {
    null || 0 => const SizedBox.shrink(),
    final n => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _Tick(
        n == 1
            ? '1 swimmer in your club so far'
            : '$n swimmers in your club so far',
      ),
    ),
  };

  List<Widget> _swimmersPage() => [
    const Text(
      'You can type them in one by one, or let a Hy-Tek file add them for '
      'you in the next step.',
    ),
    const SizedBox(height: 16),
    _Section(
      title: 'Add a swimmer',
      children: [
        _counted(),
        const Text(
          'You need their name, birthday and gender. The birthday puts them '
          'in the right age group. It also connects parents to the right '
          'child, so please check it.',
        ),
        const SizedBox(height: 12),
        _Button(
          icon: Icons.person_add_alt_1,
          label: 'Add a swimmer',
          filled: true,
          onPressed: _addSwimmer,
        ),
      ],
    ),
    const SizedBox(height: 16),
    const _Section(
      title: 'Adding more later',
      children: [
        Text(
          'Open the Training Groups tab and tap Add swimmer. You can also '
          'make your groups there. A swimmer without a group waits in '
          'Unassigned.',
        ),
      ],
    ),
  ];

  List<Widget> _hytekPage() => [
    const Text(
      'If your club uses Hy-Tek Team Manager, one PDF can add your swimmers, '
      'their birthdays and all their best times at once. No Hy-Tek? Just tap '
      'Next.',
    ),
    const SizedBox(height: 16),
    const _Section(
      title: '1. Make the PDF in Team Manager',
      children: [
        _Line('Click Reports, then Performance, then Top Times.'),
        _Line('Choose your team, and individual events only.'),
        _Line('Tick Include Birth Date.', strong: true),
        _Line('Sort by name, in the 1 column format.'),
        _Line('Open the preview and save or print it as a PDF.'),
      ],
    ),
    const SizedBox(height: 16),
    const _Section(
      title: '2. Check that birthdays are in it',
      children: [
        Text(
          'Next to each name there should be a birthday, like this made-up '
          'swimmer:',
        ),
        SizedBox(height: 12),
        HytekSample(),
        SizedBox(height: 12),
        Text(
          'Without birthdays SwimHQ can\'t read the file, because it can\'t '
          'tell who is who.',
        ),
      ],
    ),
    const SizedBox(height: 16),
    _Section(
      title: '3. Upload it here',
      children: [
        _counted(),
        const Text(
          'You see every swimmer first and choose who to add. Nothing is '
          'saved until you say so. Long course and short course can be two '
          'PDFs: upload one after the other.',
        ),
        const SizedBox(height: 12),
        _Button(
          icon: Icons.upload_file,
          label: 'Upload Hy-Tek PDF',
          filled: true,
          onPressed: _upload,
        ),
        const SizedBox(height: 12),
        Text(
          'Meet results from Meet Manager work too, but they only print '
          'ages. You then type each new swimmer\'s birthday yourself. '
          'Later, upload results in the Meet Results tab.',
          style: quietText(context),
        ),
      ],
    ),
  ];

  List<Widget> _invitePage() {
    final pending = widget.club.isPending;
    return [
      const Text(
        'Everyone gets their own login, and sees only what they need.',
      ),
      const SizedBox(height: 16),
      _Section(
        title: 'Coaches',
        children: [
          const Text(
            'Make an invite and send it to your coach. They join as an '
            'assistant coach. You decide what else they may do in the Club '
            'Management tab.',
          ),
          const SizedBox(height: 12),
          _Button(
            icon: Icons.person_add,
            label: 'Invite a coach',
            filled: true,
            onPressed: () => createAndShowInvite(
              context,
              clubId: _clubId,
              role: 'assistant_coach',
              forWhom: 'a coach',
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      _Section(
        title: 'Parents',
        children: [
          if (pending) ...[
            const _Tick(
              'Opens once SwimHQ approves your club',
              icon: Icons.hourglass_top,
            ),
            const SizedBox(height: 12),
          ],
          const Text(
            'Share one link or QR code with all your parents. They sign up, '
            'type their child\'s name and birthday, and see only their own '
            'child. Add your swimmers first, so there is a child to find.',
          ),
          const SizedBox(height: 12),
          if (pending)
            const Text(
              'You will find it in the Club Management tab, under Open join '
              'links.',
            )
          else
            _Button(
              icon: Icons.qr_code_2,
              label: 'Open join links',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      JoinLinksScreen(clubId: _clubId, clubName: _clubName),
                ),
              ),
            ),
        ],
      ),
    ];
  }
}

/// How a swimmer looks in the Hy-Tek report, with the birthday marked.
/// Not a real person.
class HytekSample extends StatelessWidget {
  const HytekSample({super.key});

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final style = Theme.of(context).textTheme.bodyMedium!;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surfaceMuted,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(BrandRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              Text('Coral Sample (10)', style: style),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: c.surface,
                  border: Border.all(color: c.success, width: 2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '5/14/2016',
                  style: style.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text('W   TEAM', style: style),
            ],
          ),
          const SizedBox(height: 6),
          Text('35.20 L F 50 Free 11/21/2026 City Open', style: style),
          Text('1:18.45 L F 100 Free 11/21/2026 City Open', style: style),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => TitledCard(
    title: title,
    child: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
}

class _Button extends StatelessWidget {
  const _Button({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.filled = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    const size = Size(64, tapHeight);
    return filled
        ? FilledButton.tonalIcon(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label),
          )
        : OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label),
          );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.words, {this.strong = false});
  final String words;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('•  '),
        Expanded(
          child: Text(
            words,
            style: strong ? const TextStyle(fontWeight: FontWeight.w700) : null,
          ),
        ),
      ],
    ),
  );
}

class _Tick extends StatelessWidget {
  const _Tick(this.words, {this.icon});
  final String words;

  /// Something other than a green tick.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    return Row(
      children: [
        Icon(
          icon ?? Icons.check_circle,
          size: 20,
          color: icon == null ? c.success : c.secondaryText,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            words,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
