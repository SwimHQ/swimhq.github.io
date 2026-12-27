import 'package:material_ui/material_ui.dart';

import '../legal.dart';
import '../settings/sign_out.dart';
import '../widgets/common.dart' show db;

/// A child whose parent still has to agree to the club keeping their
/// records (children_to_agree() in the database).
class ChildToAgree {
  const ChildToAgree({
    required this.swimmerId,
    required this.name,
    required this.clubName,
  });

  ChildToAgree.fromRow(Map<String, dynamic> row)
    : swimmerId = row['swimmer_id'] as String,
      name = '${row['first_name'] ?? ''} ${row['last_name'] ?? ''}'.trim(),
      clubName = row['club_name'] as String? ?? 'the club';

  final String swimmerId;
  final String name;
  final String clubName;
}

/// Asks a signed-in parent to agree for each linked child they haven't
/// agreed for yet, and waits until they do. Does nothing for everyone else,
/// or when the list can't be loaded (it is asked again next time).
Future<void> askParentConsentIfNeeded(BuildContext context) async {
  final List<ChildToAgree> children;
  try {
    final rows = await db.rpc('children_to_agree') as List<dynamic>;
    children = [
      for (final r in rows) ChildToAgree.fromRow(Map<String, dynamic>.from(r)),
    ];
  } catch (_) {
    return;
  }
  if (children.isEmpty || !context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => ParentConsentScreen(children: children)),
  );
}

/// One tick per child. Closes only after agreeing or signing out.
class ParentConsentScreen extends StatefulWidget {
  const ParentConsentScreen({
    super.key,
    required this.children,
    this.save,
    this.signOut,
  });

  final List<ChildToAgree> children;

  /// Tests pass their own; normally these use the database.
  final Future<void> Function(List<String> swimmerIds)? save;
  final Future<void> Function()? signOut;

  @override
  State<ParentConsentScreen> createState() => _ParentConsentScreenState();
}

class _ParentConsentScreenState extends State<ParentConsentScreen> {
  final _ticked = <String>{};
  bool _busy = false;
  String? _message;

  bool get _allTicked =>
      widget.children.every((c) => _ticked.contains(c.swimmerId));

  /// Does [action], then closes this screen.
  Future<void> _finish(Future<void> Function() action, String problem) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = problem;
      });
    }
  }

  Future<void> _agree() => _finish(() async {
    final ids = [for (final c in widget.children) c.swimmerId];
    await (widget.save ?? agreeForChildren)(ids);
  }, 'Could not save. Check your connection and try again.');

  Future<void> _signOut() => _finish(
    widget.signOut ?? signOutHere,
    'Could not sign out. Check your connection and try again.',
  );

  @override
  Widget build(BuildContext context) {
    final one = widget.children.length == 1;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      one
                          ? 'Your permission for ${widget.children.first.name}'
                          : 'Your permission for your children',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'The club keeps ${one ? "your child's" : "your children's"} '
                      'name, birthday, attendance, swim times, meets and '
                      'monthly dues in SwimHQ. Swimmers under 18 need a '
                      'parent or guardian to agree to this. You are asked '
                      'once for each child.',
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => openLegalPage(privacyPolicyUrl),
                        child: const Text('Read the privacy policy'),
                      ),
                    ),
                    for (final c in widget.children)
                      CheckboxListTile(
                        value: _ticked.contains(c.swimmerId),
                        onChanged: _busy
                            ? null
                            : (v) => setState(
                                () => v == true
                                    ? _ticked.add(c.swimmerId)
                                    : _ticked.remove(c.swimmerId),
                              ),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          childConsentText(name: c.name, club: c.clubName),
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _allTicked && !_busy ? _agree : null,
                      child: const Text('Agree and continue'),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Not your child, or you don\'t agree? Ask the head '
                      'coach to unlink you or to remove the swimmer, or '
                      'email $contactEmail.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    TextButton(
                      onPressed: _busy ? null : _signOut,
                      child: const Text('Sign out'),
                    ),
                    if (_message != null) ...[
                      const SizedBox(height: 12),
                      Text(_message!, textAlign: TextAlign.center),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
