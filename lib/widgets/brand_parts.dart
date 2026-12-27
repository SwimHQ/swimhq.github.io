import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../brand/brand_tokens.dart';
import '../brand/swimhq_logo.dart';

// SwimHQ-styled building blocks shared by several screens: the top bar
// title, the row of buttons, the navy main card and the date block.

/// Smallest height of something you tap on a phone.
const double tapHeight = 48;

/// Height of a top bar that holds a [ClubBarTitle].
const double clubBarHeight = 68;

/// The title of a club's top bar: the SwimHQ logo with the club's name
/// under it.
class ClubBarTitle extends StatelessWidget {
  const ClubBarTitle({super.key, required this.clubName});
  final String clubName;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SwimHQLogo.horizontal(height: 20),
      const SizedBox(height: 4),
      Text(
        clubName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleSmall,
      ),
    ],
  );
}

/// A row of joined buttons to pick one of a few things. The picked one is
/// light blue and underlined, so it doesn't rely on colour alone. Fills
/// the width; slides sideways when the words don't fit.
class ButtonRow<T> extends StatelessWidget {
  const ButtonRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });
  final List<(T, String)> options;

  /// Null when nothing is picked yet (unless null is one of [options]).
  final T? selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final style = Theme.of(context).textTheme.labelLarge!;
    final scaler = MediaQuery.textScalerOf(context);
    // How wide each button is with 8 pixels either side of its words.
    final widths = [
      for (final (_, label) in options)
        math.max(tapHeight, () {
          final tp = TextPainter(
            text: TextSpan(text: label, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final w = tp.width.ceilToDouble() + 16;
          tp.dispose();
          return w;
        }()),
    ];
    final total = widths.fold(0.0, (sum, w) => sum + w) + options.length - 1;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: c.fieldBorder),
        borderRadius: BorderRadius.circular(BrandRadius.md),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(BrandRadius.md),
        child: Material(
          color: c.surface,
          child: LayoutBuilder(
            builder: (context, box) {
              final spare = math.max(0.0, box.maxWidth - total);
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, (value, label)) in options.indexed) ...[
                      if (i > 0)
                        Container(
                          width: 1,
                          height: tapHeight,
                          color: c.fieldBorder,
                        ),
                      _button(
                        c,
                        style,
                        value,
                        label,
                        widths[i] + spare / options.length,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _button(
    BrandPalette c,
    TextStyle style,
    T value,
    String label,
    double width,
  ) {
    final on = value == selected;
    return Semantics(
      button: true,
      selected: on,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        onTap: () => onSelected(value),
        child: Ink(
          width: width,
          height: tapHeight,
          decoration: BoxDecoration(
            color: on ? c.blueTint : null,
            border: on
                ? Border(bottom: BorderSide(color: c.accent, width: 3))
                : null,
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: style.copyWith(color: on ? c.accent : c.text),
            ),
          ),
        ),
      ),
    );
  }
}

/// The main card of a page, in brand navy: what matters right now. A small
/// cyan [title] with [trailing] beside it, then [children] in white.
class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.title,
    this.trailing,
    required this.children,
  });
  final String title;
  final String? trailing;
  final List<Widget> children;

  /// The thin lines between rows inside the card.
  static const line = Color(0x38FFFFFF);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final white = text.bodyMedium!.copyWith(color: BrandColors.white);
    return Material(
      // Navy on a navy page would disappear, so dark mode uses its blue.
      color: dark ? BrandPalette.dark.blueTint : BrandColors.navy,
      borderRadius: BorderRadius.circular(BrandRadius.lg),
      child: Padding(
        padding: const EdgeInsets.all(BrandSpacing.lg),
        child: DefaultTextStyle(
          style: white,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: text.titleMedium!.copyWith(
                        color: BrandColors.cyan,
                      ),
                    ),
                  ),
                  if (trailing != null) Text(trailing!),
                ],
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// The main button on a [HeroCard]: solid blue, or in dark mode light blue
/// with navy words, so it stands out from the card in both.
class HeroButton extends StatelessWidget {
  const HeroButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        backgroundColor: dark ? BrandPalette.dark.accent : BrandColors.action,
        foregroundColor: dark ? BrandColors.navy : BrandColors.white,
        iconColor: dark ? BrandColors.navy : BrandColors.white,
        textStyle: Theme.of(context).textTheme.titleMedium,
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 22),
      label: Text(label),
    );
  }
}

/// A white card with a heading, and [action] at the end of the heading.
class TitledCard extends StatelessWidget {
  const TitledCard({
    super.key,
    required this.title,
    this.action,
    required this.child,
    this.onTap,
  });
  final String title;
  final Widget? action;
  final Widget child;

  /// Makes the whole card tappable.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                ?action,
              ],
            ),
            child,
          ],
        ),
      ),
    ),
  );
}

/// A blue text link with an arrow, tall enough to tap easily.
class CardLink extends StatelessWidget {
  const CardLink({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = Icons.chevron_right,
  });
  final String label;
  final VoidCallback onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(tapHeight, tapHeight),
    ),
    onPressed: onPressed,
    iconAlignment: IconAlignment.end,
    icon: Icon(icon, size: 20),
    label: Text(label),
  );
}

/// A small calendar page: the day over the date. [filled] for today.
class DateBlock extends StatelessWidget {
  const DateBlock({
    super.key,
    required this.day,
    required this.date,
    this.filled = false,
    this.tinted = false,
  });

  /// "Tue".
  final String day;

  /// The day of the month.
  final int date;
  final bool filled;

  /// Light blue instead of grey, for events.
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    final text = Theme.of(context).textTheme;
    final colour = filled
        ? BrandColors.white
        : tinted
        ? c.accent
        : c.text;
    return Container(
      constraints: const BoxConstraints(minWidth: 46, minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: filled
            ? BrandColors.action
            : tinted
            ? c.blueTint
            : c.background,
        borderRadius: BorderRadius.circular(BrandRadius.md),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(day, style: text.labelMedium!.copyWith(color: colour)),
          Text(
            '$date',
            style: text.titleMedium!.copyWith(
              color: colour,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// A percentage as a bar, with a line at the goal. Green once the goal is
/// reached.
class GoalBar extends StatelessWidget {
  const GoalBar({super.key, required this.percent, required this.goal});
  final int percent;
  final int goal;

  @override
  Widget build(BuildContext context) {
    final c = BrandPalette.of(context);
    return ExcludeSemantics(
      child: SizedBox(
        height: 18,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            LinearProgressIndicator(
              value: (percent / 100).clamp(0, 1).toDouble(),
              minHeight: 10,
              borderRadius: BorderRadius.circular(5),
              backgroundColor: c.border,
              color: percent >= goal ? c.success : c.accent,
            ),
            Positioned.fill(
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: goal / 100,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(width: 2, height: 18, color: c.text),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
