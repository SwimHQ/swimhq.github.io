import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../widgets/brand_parts.dart' show smallPrint, tapHeight;

// A guided tour over the real app. It opens the real screens itself, dims
// them, lights up one thing at a time and explains it in a small card.
//
// While it runs, taps don't reach the app underneath, so a tour can never
// change anything in the club. What the tours say is in coach_tutorial.dart.

/// How a step finds the thing to light up: by the words or the tooltip on
/// it, so the screens themselves don't need to know about the tour.
class TourTarget {
  /// The button, menu line or tab with these words on it.
  const TourTarget.label(String words) : this._(words, _Kind.label);

  /// The whole card with these words in it.
  const TourTarget.card(String words) : this._(words, _Kind.card);

  /// Just the words.
  const TourTarget.words(String words) : this._(words, _Kind.words);

  /// The icon button whose tooltip ends with this.
  const TourTarget.tip(String tip) : this._(tip, _Kind.tip);

  /// The box with this hint or label inside.
  const TourTarget.field(String hint) : this._(hint, _Kind.field);

  const TourTarget._(this.text, this._kind);

  final String text;
  final _Kind _kind;

  static bool _isButton(Widget w) =>
      w is ButtonStyleButton ||
      w is FloatingActionButton ||
      w is ListTile ||
      w is NavigationDestination ||
      w is RawChip ||
      w is ExpansionTile ||
      w is Tab;

  static bool _isCard(Widget w) => w is Card;

  /// Finds it inside [root], looking only at what is showing. [skip] is
  /// left out: the side menu, while it is still sliding away.
  Element? find(Element root, {Element? skip}) {
    Element? found;
    void visit(Element e) {
      if (found != null || e == skip) return;
      if (_matches(e.widget)) {
        found = e;
        return;
      }
      // Skips the tabs and pages that are open but hidden.
      e.debugVisitOnstageChildren(visit);
    }

    visit(root);
    final hit = found;
    if (hit == null) return null;
    final around = switch (_kind) {
      _Kind.label => _isButton,
      _Kind.card => _isCard,
      _ => null,
    };
    if (around == null || around(hit.widget)) return hit;
    Element? outer;
    hit.visitAncestorElements((a) {
      if (a == root) return false;
      if (around(a.widget)) outer = a;
      return outer == null;
    });
    return outer ?? hit;
  }

  bool _matches(Widget w) => switch (_kind) {
    _Kind.tip => w is Tooltip && (w.message ?? '').endsWith(text),
    _Kind.field =>
      w is TextField &&
          (w.decoration?.hintText == text || w.decoration?.labelText == text),
    _ => w is Text && w.data == text,
  };
}

enum _Kind { label, card, words, tip, field }

/// Where in the app a step happens.
sealed class TourPlace {
  const TourPlace();
}

/// One of the tabs at the bottom.
class TourTab extends TourPlace {
  const TourTab(this.index);
  final int index;

  @override
  bool operator ==(Object other) => other is TourTab && other.index == index;
  @override
  int get hashCode => index;
}

/// The side menu, slid open.
class TourMenu extends TourPlace {
  const TourMenu();
}

/// A page the tour opens on top. Steps in a row with the same [name] stay
/// on the same page. [build] answers null when there is nothing to show
/// yet, for example no swimmers: the step then stays on the first tab.
class TourPage<T> extends TourPlace {
  const TourPage(this.name, this.build);
  final String name;
  final Widget? Function(T info) build;
  Widget? make(Object? info) => build(info as T);

  @override
  bool operator ==(Object other) => other is TourPage && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

/// One card of the tour.
class TourStep {
  const TourStep(
    this.title,
    this.text, {
    required this.at,
    this.target,
    this.pageTab,
  });
  final String title;
  final String text;
  final TourPlace at;

  /// What to light up. Null for a card about the whole screen. When it
  /// can't be found (say, a new club without any groups) the card shows
  /// without the light.
  final TourTarget? target;

  /// Which tab to open at the top of a page that has them, from 0.
  final int? pageTab;
}

/// What the tour needs from the screen it walks through.
abstract interface class TourStage {
  /// The page the tabs are on.
  BuildContext get context;
  void showTab(int index);
  void openMenu();
  void closeMenu();

  /// The side menu, while it is open.
  Element? get menu;
}

/// Runs [steps] on [stage]. Answers true when the person reached the end,
/// false when they stopped before. Without [canStop] there is no X.
Future<bool> runTour({
  required TourStage stage,
  required String name,
  required List<TourStep> steps,
  Object? info,
  bool canStop = true,
}) {
  final done = Completer<bool>();
  final overlay = Navigator.of(stage.context).overlay!;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Tour(
      stage: stage,
      name: name,
      steps: steps,
      info: info,
      canStop: canStop,
      onEnd: (finished) {
        if (done.isCompleted) return;
        entry.remove();
        done.complete(finished);
      },
    ),
  );
  overlay.insert(entry);
  return done.future;
}

class _Tour extends StatefulWidget {
  const _Tour({
    required this.stage,
    required this.name,
    required this.steps,
    required this.info,
    required this.canStop,
    required this.onEnd,
  });
  final TourStage stage;
  final String name;
  final List<TourStep> steps;
  final Object? info;
  final bool canStop;
  final ValueChanged<bool> onEnd;

  @override
  State<_Tour> createState() => _TourState();
}

class _TourState extends State<_Tour> {
  static const _check = Duration(milliseconds: 100);

  int _index = 0;

  /// What is lit up now, and where it is on the screen.
  Element? _lit;
  Rect? _hole;

  /// How often this step's target was brought back into view.
  int _pulls = 0;

  /// The page the tour opened, if any.
  Route<void>? _page;
  TourPlace? _pagePlace;
  final _pageKey = GlobalKey();

  late final ModalRoute<Object?> _home = ModalRoute.of(widget.stage.context)!;
  late final Timer _follow;
  bool _ended = false;

  final _focus = FocusNode(debugLabel: 'Tour');

  @override
  void initState() {
    super.initState();
    // Keeps the light on its target while a page is still loading.
    _follow = Timer.periodic(_check, (_) => _measure());
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  @override
  void dispose() {
    _follow.cancel();
    _focus.dispose();
    super.dispose();
  }

  TourStep get _step => widget.steps[_index];

  void _go(int index) {
    if (_ended) return;
    if (index >= widget.steps.length) return _end(true);
    if (index < 0) return;
    setState(() {
      _index = index;
      _lit = null;
      _hole = null;
      _pulls = 0;
    });
    _show();
  }

  void _end(bool finished) {
    if (_ended) return;
    _ended = true;
    if (widget.stage.context.mounted) {
      _closePage();
      widget.stage.closeMenu();
    }
    widget.onEnd(finished);
  }

  void _closePage() {
    final page = _page;
    _page = null;
    _pagePlace = null;
    if (page != null && page.isActive) {
      page.navigator!.popUntil((r) => r == _home);
    }
  }

  /// Opens the step's screen, then finds and lights up its target.
  Future<void> _show() async {
    final step = _step;
    // True when another step (or the end) came meanwhile.
    bool gone() => !mounted || _ended || _step != step;
    if (gone()) return;
    if (!widget.stage.context.mounted) return _end(false);

    final root = _open(step.at);
    _focus.requestFocus();
    final tab = step.pageTab ?? 0;
    var tabDone = step.pageTab == null;
    final target = step.target;
    if (tabDone && target == null) return;

    // Up to 6 seconds for the page to load.
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(_check);
      if (gone()) return;
      final at = root();
      if (at == null) continue;
      if (!tabDone) {
        final bar = _first(at, (w) => w is TabBar);
        if (bar == null) {
          if (_loading(at)) continue;
          return;
        }
        DefaultTabController.maybeOf(bar)?.animateTo(tab);
        tabDone = true;
        continue;
      }
      if (target == null) return;
      final found = _find(target, at) ?? await _lookFurther(at, target, gone);
      if (gone()) return;
      if (found != null) {
        await _bringIntoView(found);
        if (gone()) return;
        // Bringing it into view can draw the list again.
        _lit = found.mounted ? found : _find(target, root() ?? at);
        _measure();
        return;
      }
      if (!_loading(at) && i > 5) return;
    }
  }

  /// Goes to [place]. Answers where to look for the step's target.
  Element? Function() _open(TourPlace place) {
    final stage = widget.stage;
    Element home() => stage.context as Element;
    if (_page?.isActive != true) {
      _page = null;
      _pagePlace = null;
    }
    if (_page != null && _pagePlace != place) _closePage();
    if (place is! TourMenu) stage.closeMenu();
    switch (place) {
      case TourTab(:final index):
        stage.showTab(index);
        return home;
      case TourMenu():
        stage.openMenu();
        return () => stage.menu;
      case TourPage():
        Element? page() => _pageKey.currentContext as Element?;
        if (_page != null) return page;
        final screen = place.make(widget.info);
        if (screen == null) {
          stage.showTab(0);
          return home;
        }
        final route = MaterialPageRoute<void>(
          builder: (_) => KeyedSubtree(key: _pageKey, child: screen),
        );
        _page = route;
        _pagePlace = place;
        unawaited(
          Navigator.of(stage.context).push(route).then((_) {
            // The phone's own back button closed it: the tour stops too.
            if (_page == route) _end(false);
          }),
        );
        return page;
    }
  }

  Element? _find(TourTarget target, Element root) =>
      target.find(root, skip: _step.at is TourMenu ? null : widget.stage.menu);

  static Element? _first(Element root, bool Function(Widget) test) {
    Element? found;
    void visit(Element e) {
      if (found != null) return;
      if (test(e.widget)) {
        found = e;
      } else {
        e.debugVisitOnstageChildren(visit);
      }
    }

    visit(root);
    return found;
  }

  static bool _loading(Element root) =>
      _first(root, (w) => w is CircularProgressIndicator) != null;

  /// Long lists only draw what is near the screen, so scrolls down the
  /// page from the top until [target] is drawn. Goes back when it isn't
  /// there.
  Future<Element?> _lookFurther(
    Element root,
    TourTarget target,
    bool Function() gone,
  ) async {
    final list = _first(
      root,
      (w) =>
          w is Scrollable &&
          axisDirectionIsReversed(w.axisDirection) == false &&
          axisDirectionToAxis(w.axisDirection) == Axis.vertical,
    );
    if (list == null) return null;
    final at = ((list as StatefulElement).state as ScrollableState).position;
    if (!at.hasContentDimensions) return null;
    final start = at.pixels;
    for (var y = 0.0; ; y += at.viewportDimension * 0.7) {
      at.jumpTo(math.min(y, at.maxScrollExtent));
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
      if (gone() || !root.mounted) return null;
      final found = _find(target, root);
      if (found != null) return found;
      if (!list.mounted) return null;
      if (y >= at.maxScrollExtent) break;
    }
    if (list.mounted) at.jumpTo(math.min(start, at.maxScrollExtent));
    return null;
  }

  Future<void> _bringIntoView(Element e) async {
    final box = e.renderObject;
    final list = Scrollable.maybeOf(e);
    if (box is! RenderBox || !box.hasSize || list == null) return;
    // Already easy to see, clear of the card at the bottom: leave it.
    final room = MediaQuery.sizeOf(context).height;
    final top = box.localToGlobal(Offset.zero).dy;
    if (top > 60 && top + box.size.height < room * 0.55) return;
    await Scrollable.ensureVisible(
      e,
      alignment: 0.08,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  /// Works out where the lit thing is right now.
  void _measure() {
    if (!mounted || _ended) return;
    if (!widget.stage.context.mounted) return _end(false);
    var lit = _lit;
    if (lit == null) return;
    Rect? hole;
    // A row can turn into another one when more of the page loads.
    if (lit.mounted && _step.target!.find(lit) != null) {
      final box = lit.renderObject;
      if (box is RenderBox && box.attached && box.hasSize) {
        hole = box.localToGlobal(Offset.zero) & box.size;
        final list = Scrollable.maybeOf(lit);
        final seen = list?.context.findRenderObject();
        if (seen is RenderBox && seen.hasSize) {
          // Only the part inside its list, not over the bars around it.
          final whole = hole;
          hole = hole.intersect(seen.localToGlobal(Offset.zero) & seen.size);
          // Something above it finished loading and pushed it away.
          if (hole.height < math.min(whole.height, 100) &&
              _pulls < 10 &&
              !list!.position.isScrollingNotifier.value) {
            _pulls++;
            unawaited(_bringIntoView(lit));
          }
        }
      }
    } else {
      // The page drew itself again with new data: find it once more.
      final root = switch (_step.at) {
        TourTab() => widget.stage.context as Element,
        TourMenu() => widget.stage.menu,
        TourPage() =>
          (_pageKey.currentContext ?? widget.stage.context) as Element,
      };
      _lit = root == null ? null : _find(_step.target!, root);
      // Still loading: keeps looking until it is back.
      _lit ??= lit;
    }
    if (hole != _hole) setState(() => _hole = hole);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screen = Offset.zero & media.size;
    var hole = _hole?.inflate(4).intersect(screen.deflate(2));
    if (hole != null && (hole.width < 8 || hole.height < 8)) hole = null;
    final last = _index == widget.steps.length - 1;
    return BlockSemantics(
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (widget.canStop) _end(false);
          },
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _go(math.min(_index + 1, widget.steps.length - 1)),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _go(_index - 1),
        },
        child: FocusScope(
          child: Stack(
            children: [
              // The dimmed app. It takes every tap; a tap on the lit thing
              // goes on, because people try to tap what is lit.
              Positioned.fill(
                child: ExcludeSemantics(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) {
                      if (hole?.contains(d.globalPosition) ?? false) {
                        _go(_index + 1);
                      }
                    },
                    child: CustomPaint(painter: _Dimmer(hole)),
                  ),
                ),
              ),
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: _BesideHole(hole, media.padding),
                  child: TourCard(
                    tour: widget.name,
                    title: _step.title,
                    text: _step.text,
                    index: _index,
                    count: widget.steps.length,
                    nextFocus: _focus,
                    onBack: _index == 0 ? null : () => _go(_index - 1),
                    onNext: () => _go(_index + 1),
                    onStop: widget.canStop ? () => _end(false) : null,
                    nextLabel: last ? 'Done' : 'Next',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The card with the words: what this is, and Back and Next.
class TourCard extends StatelessWidget {
  const TourCard({
    super.key,
    required this.tour,
    required this.title,
    required this.text,
    required this.index,
    required this.count,
    required this.onBack,
    required this.onNext,
    required this.onStop,
    required this.nextLabel,
    this.nextFocus,
  });
  final String tour;
  final String title;
  final String text;
  final int index;
  final int count;
  final VoidCallback? onBack;
  final VoidCallback onNext;

  /// Null while the tour has to be finished: no X then.
  final VoidCallback? onStop;
  final String nextLabel;
  final FocusNode? nextFocus;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final theme = Theme.of(context).textTheme;
    return Material(
      color: c.surface,
      elevation: 8,
      borderRadius: BorderRadius.circular(BrandRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            value: (index + 1) / count,
            minHeight: 4,
            semanticsLabel: 'Tutorial progress',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$tour, ${index + 1} of $count',
                    style: smallPrint(context).copyWith(color: c.secondaryText),
                  ),
                ),
                if (onStop == null)
                  const SizedBox(height: tapHeight, width: 12)
                else
                  IconButton(
                    tooltip: 'Stop the tour',
                    icon: const Icon(Icons.close),
                    onPressed: onStop,
                  ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, style: theme.titleMedium),
                    const SizedBox(height: 4),
                    Text(text, style: theme.bodyMedium),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 12, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (onBack == null)
                  const SizedBox.shrink()
                else
                  TextButton(onPressed: onBack, child: const Text('Back')),
                FilledButton(
                  focusNode: nextFocus,
                  onPressed: onNext,
                  child: Text(nextLabel),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Darkens everything except [hole], which gets a bright ring.
class _Dimmer extends CustomPainter {
  _Dimmer(this.hole);
  final Rect? hole;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = Paint()..color = BrandColors.navy.withValues(alpha: 0.66);
    final h = hole;
    if (h == null) {
      canvas.drawRect(Offset.zero & size, dark);
      return;
    }
    final gap = RRect.fromRectAndRadius(
      h,
      const Radius.circular(BrandRadius.md),
    );
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRRect(gap),
        dark,
      )
      ..drawRRect(
        gap,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = BrandColors.cyan,
      );
  }

  @override
  bool shouldRepaint(_Dimmer old) => old.hole != hole;
}

/// Puts the card under the lit thing, or above it when there is no room.
class _BesideHole extends SingleChildLayoutDelegate {
  _BesideHole(this.hole, this.padding);
  final Rect? hole;
  final EdgeInsets padding;

  static const double _gap = 12;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) => BoxConstraints(
    maxWidth: math.min(400, box.maxWidth - 2 * _gap),
    minWidth: math.min(400, box.maxWidth - 2 * _gap),
    maxHeight: math.max(
      160,
      // Large words: the card scrolls instead of covering everything.
      (box.maxHeight - padding.vertical) * 0.6,
    ),
  );

  @override
  Offset getPositionForChild(Size size, Size card) {
    final h = hole;
    final top = padding.top + _gap;
    final bottom = size.height - padding.bottom - _gap - card.height;
    if (h == null) return Offset((size.width - card.width) / 2, bottom);
    final double y;
    if (h.bottom + _gap <= bottom) {
      y = h.bottom + _gap;
    } else if (h.top - _gap - card.height >= top) {
      y = h.top - _gap - card.height;
    } else {
      // Something big: covers its far end, not its start.
      y = h.top < size.height * 0.4 ? bottom : top;
    }
    final double x = (h.center.dx - card.width / 2).clamp(
      _gap,
      math.max(_gap, size.width - card.width - _gap),
    );
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_BesideHole old) =>
      old.hole != hole || old.padding != padding;
}
