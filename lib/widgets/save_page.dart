import 'package:material_ui/material_ui.dart';

import '../settings/settings_button.dart';
import 'brand_parts.dart';
import 'common.dart';

/// A settings page with a Save button at the bottom. Leaving it with
/// changes that aren't saved asks first.
class SavePage extends StatelessWidget {
  const SavePage({
    super.key,
    required this.title,
    required this.changed,
    required this.saving,
    required this.onSave,
    required this.children,
  });
  final String title;
  final bool changed;
  final bool saving;

  /// Null while something on the page still has to be fixed.
  final VoidCallback? onSave;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !changed,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final navigator = Navigator.of(context);
      final leave = await confirm(
        context,
        title: 'Leave without saving?',
        message: 'Your changes will be lost.',
        yes: 'Leave',
      );
      if (leave) navigator.pop();
    },
    child: Scaffold(
      appBar: AppBar(title: Text(title), actions: const [TopBarEnd()]),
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
                onPressed: changed && !saving ? onSave : null,
                child: Text(saving ? 'Saving...' : 'Save'),
              ),
            ),
          ),
        ),
      ),
      body: PageWidth(
        maxWidth: 560,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: children,
        ),
      ),
    ),
  );
}
