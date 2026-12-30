import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../settings/settings_button.dart';
import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../logic.dart' show readHexColour;
import '../models.dart';

/// The Supabase connection, shared by every screen.
SupabaseClient get db => Supabase.instance.client;

/// Calls a database function that returns rows, and reads ALL of them.
/// The server sends at most 1000 rows per request, so a long list (like
/// a school's top-10 Hall of Fame) is read in pages.
Future<List<Map<String, dynamic>>> rpcAllRows(
  String function, {
  Map<String, dynamic>? params,
  int pageSize = 1000,
}) async {
  final rows = <Map<String, dynamic>>[];
  while (true) {
    final page = await db
        .rpc(function, params: params)
        .range(rows.length, rows.length + pageSize - 1);
    final list = List<Map<String, dynamic>>.from(page as List);
    rows.addAll(list);
    if (list.length < pageSize) return rows;
  }
}

/// Reads ALL rows of a table query, page by page, like [rpcAllRows].
/// [query] must build a fresh query each time and order it by something
/// unique (for example the id), so no row is skipped or read twice.
Future<List<Map<String, dynamic>>> selectAllRows(
  PostgrestTransformBuilder<PostgrestList> Function() query, {
  int pageSize = 1000,
}) async {
  final rows = <Map<String, dynamic>>[];
  while (true) {
    final page = await query().range(rows.length, rows.length + pageSize - 1);
    rows.addAll(page);
    if (page.length < pageSize) return rows;
  }
}

/// The nicknames coaches set in a club, by swimmer id. Empty when they
/// can't be read, e.g. before the "swimmer nicknames" SQL is run, so a
/// missing nickname never stops a screen from opening.
Future<Map<String, String>> loadNicknames(String clubId) async {
  try {
    final rows = await selectAllRows(
      () => db
          .from('swimmers')
          .select('id, nickname')
          .eq('club_id', clubId)
          .not('nickname', 'is', null)
          .order('id'),
    );
    return {
      for (final r in rows)
        r['id'] as String: ?tidyNickname(r['nickname'] as String?),
    };
  } catch (_) {
    return const {};
  }
}

/// True while the app owner is previewing the app as a parent or swimmer
/// ("View as"). Every button that saves something goes through
/// [runAction], which refuses to run while this is on. The database
/// blocks the app owner's changes inside clubs too, so this is a second
/// lock, not the only one.
class PreviewMode {
  PreviewMode._();
  static int _depth = 0;
  static bool get active => _depth > 0;
  static void enter() => _depth++;
  static void leave() => _depth = _depth > 0 ? _depth - 1 : 0;
}

/// Runs a database action and shows the outcome at the bottom of the
/// screen: [done] when it worked, the database's own message when not
/// (for example "You don't have permission to move swimmers.").
/// Returns true when it worked.
Future<bool> runAction(
  BuildContext context,
  Future<void> Function() action, {
  String? done,
  SnackBarAction? undo,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (PreviewMode.active) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Preview only: nothing was changed.')),
    );
    return false;
  }
  try {
    await action();
    if (done != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(done),
          action: undo,
          duration: Duration(seconds: undo == null ? 4 : 10),
        ),
      );
    }
    return true;
  } on PostgrestException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (e) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Something went wrong. Check your connection and '
          'try again.',
        ),
      ),
    );
  }
  return false;
}

/// Asks a yes/no question. Returns true if the person tapped [yes].
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String yes = 'OK',
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return answer == true;
}

/// The colours a coach can pick for a group, saved by name.
const groupColours = <String, Color>{
  // Saved by name, so these shades can change without touching any data.
  // Clear, modern tones that sit well next to the SwimHQ blue.
  'blue': BrandColors.blue,
  'green': Color(0xFF16A34A),
  'yellow': Color(0xFFFACC15),
  'orange': Color(0xFFF97316),
  'red': Color(0xFFDC2626),
  'purple': Color(0xFF7C3AED),
  'grey': Color(0xFF64748B),
  'gold': Color(0xFFC9A227),
  'silver': Color(0xFF9CA3AF),
  'bronze': Color(0xFFA0522D),
};

/// A group's saved colour: a name from [groupColours] or the coach's own
/// "#1A2B3C". Null when it has none.
Color? groupColour(String? saved) {
  if (saved == null) return null;
  final own = readHexColour(saved);
  return groupColours[saved] ?? (own == null ? null : Color(own));
}

/// Keeps a page from stretching across a wide computer screen: the
/// content stops at [maxWidth] and sits in the middle. On phones it
/// changes nothing.
class PageWidth extends StatelessWidget {
  const PageWidth({
    super.key,
    required this.child,
    this.maxWidth = BrandLayout.pageMaxWidth,
    this.heightFactor,
  });

  final Widget child;
  final double maxWidth;

  /// 1 makes it only as tall as [child] (e.g. a bar at the bottom).
  final double? heightFactor;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: heightFactor,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// A round badge with the group's level number in the group's colour.
class LevelBadge extends StatelessWidget {
  const LevelBadge({super.key, required this.level, this.colour, this.radius});

  final int? level;
  final String? colour;

  /// Null for the usual size (20).
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = groupColour(colour) ?? scheme.primaryContainer;
    final fg = bg.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return CircleAvatar(
      radius: radius,
      backgroundColor: level == null ? scheme.surfaceContainerHighest : bg,
      foregroundColor: level == null ? scheme.onSurfaceVariant : fg,
      child: Text(level?.toString() ?? '–'),
    );
  }
}

/// A message shown in place of a list while it loads or when it failed.
class LoadState extends StatelessWidget {
  const LoadState({super.key, this.error, this.onRetry});

  final Object? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (error == null) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Text(
            error is PostgrestException
                ? (error as PostgrestException).message
                : 'Could not load this. Check your connection.',
          ),
          const SizedBox(height: 8),
          if (onRetry != null)
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

/// A small link that opens a longer explanation, so the page itself stays
/// short: "How it counts".
class HelpLink extends StatelessWidget {
  HelpLink({
    Key? key,
    required String label,
    required String title,
    required String message,
  }) : this.later(key: key, label: label, title: title, message: () => message);

  /// The words are made when the button is tapped.
  const HelpLink.later({
    super.key,
    required this.label,
    required this.title,
    required this.message,
  });
  final String label;
  final String title;
  final String Function() message;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message())),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
    child: Text(label),
  );
}

/// A "See all (12)" button under a short list. Opens [page] full screen
/// with [title] at the top.
class SeeAllButton extends StatelessWidget {
  const SeeAllButton({
    super.key,
    required this.count,
    required this.title,
    required this.page,
  });
  final int count;
  final String title;
  final Widget page;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(actions: const [TopBarEnd()], title: Text(title)),
              body: ListView(children: [page]),
            ),
          ),
        ),
        child: Text('See all ($count)'),
      ),
    );
  }
}
