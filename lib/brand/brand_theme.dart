import 'package:material_ui/material_ui.dart';

import 'brand_colors.dart';
import 'brand_tokens.dart';

/// The app's look, built from the SwimHQ design tokens.
///
/// Comes in two versions: light (the usual look) and dark (the same
/// brand on midnight navy, turned on in Settings).
///
/// Light and calm: a light grey page, white cards with a thin border,
/// navy text, and electric blue only for things you can tap or that are
/// selected. Every button, field, card, dialog and tab in the app picks
/// its style up from here, so screens don't set colours themselves.
ThemeData brandTheme([Brightness brightness = Brightness.light]) {
  final c = BrandPalette.forBrightness(brightness);
  final dark = brightness == Brightness.dark;
  final shadow = dark ? Colors.black : BrandColors.navy;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: BrandColors.blue,
        brightness: brightness,
      ).copyWith(
        primary: c.accent,
        onPrimary: dark ? BrandColors.navy : BrandColors.white,
        primaryContainer: c.blueTint,
        onPrimaryContainer: dark
            ? const Color(0xFFCCE4FF)
            : const Color(0xFF00336B),
        secondary: dark ? const Color(0xFFB8C7E0) : BrandColors.navy,
        onSecondary: dark ? BrandColors.navy : BrandColors.white,
        secondaryContainer: c.blueTint,
        onSecondaryContainer: c.text,
        tertiary: dark ? BrandColors.cyan : const Color(0xFF007A8F),
        onTertiary: dark ? BrandColors.navy : BrandColors.white,
        surface: c.surface,
        onSurface: c.text,
        onSurfaceVariant: c.secondaryText,
        surfaceContainerLowest: dark ? c.background : BrandColors.white,
        surfaceContainerLow: dark ? c.background : const Color(0xFFF8FAFC),
        surfaceContainer: c.background,
        surfaceContainerHigh: c.surfaceMuted,
        surfaceContainerHighest: dark ? c.border : const Color(0xFFE5EAF0),
        outline: c.borderStrong,
        outlineVariant: c.border,
        error: c.danger,
        onError: dark ? BrandColors.navy : BrandColors.white,
        inverseSurface: c.floating,
        onInverseSurface: BrandColors.white,
        inversePrimary: BrandColors.cyan,
        shadow: dark ? Colors.black : BrandColors.navy,
        scrim: dark ? Colors.black : BrandColors.navy,
        surfaceTint: Colors.transparent,
      );

  final text = BrandType.textTheme(c);
  const radiusMd = BorderRadius.all(Radius.circular(BrandRadius.md));
  const radiusLg = BorderRadius.all(Radius.circular(BrandRadius.lg));
  const radiusXl = BorderRadius.all(Radius.circular(BrandRadius.xl));
  const buttonPadding = EdgeInsets.symmetric(horizontal: 18, vertical: 12);
  const buttonShape = RoundedRectangleBorder(borderRadius: radiusMd);
  final buttonText = text.labelLarge;

  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: radiusMd,
        borderSide: BorderSide(color: color, width: width),
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: BrandType.fontFamily,
    textTheme: text,
    primaryTextTheme: text,
    scaffoldBackgroundColor: c.background,
    canvasColor: c.background,
    dividerColor: c.border,
    splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,
    visualDensity: VisualDensity.standard,

    // Top bar: white with a thin line under it, so the logo stands out.
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: BrandSpacing.lg,
      titleTextStyle: text.titleLarge,
      iconTheme: IconThemeData(color: c.text, size: 22),
      actionsIconTheme: IconThemeData(color: c.secondaryText, size: 22),
      shape: Border(bottom: BorderSide(color: c.border)),
    ),

    // Tabs: navy text, electric blue for the selected one.
    tabBarTheme: TabBarThemeData(
      labelColor: c.accent,
      unselectedLabelColor: c.secondaryText,
      labelStyle: text.labelLarge,
      unselectedLabelStyle: text.labelLarge?.copyWith(
        fontWeight: FontWeight.w500,
      ),
      indicatorColor: c.accent,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: c.border,
      overlayColor: WidgetStatePropertyAll(
        BrandColors.blue.withValues(alpha: 0.06),
      ),
    ),

    // Bottom bar: white, blue pill behind the selected item.
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      // A faint shadow keeps the bar apart from the page above it.
      elevation: 2,
      shadowColor: shadow.withValues(alpha: 0.25),
      height: 68,
      indicatorColor: c.blueTint,
      indicatorShape: const StadiumBorder(),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelMedium?.copyWith(
          color: states.contains(WidgetState.selected)
              ? c.accent
              : c.secondaryText,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? c.accent
              : c.secondaryText,
        ),
      ),
    ),

    // Cards: white, thin border, no heavy shadow.
    cardTheme: CardThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.symmetric(vertical: BrandSpacing.xs + 2),
      shape: RoundedRectangleBorder(
        borderRadius: radiusLg,
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
    ),

    listTileTheme: ListTileThemeData(
      iconColor: c.secondaryText,
      textColor: c.text,
      titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      subtitleTextStyle: text.bodyMedium?.copyWith(color: c.secondaryText),
      leadingAndTrailingTextStyle: text.bodyMedium,
      selectedColor: c.accent,
      selectedTileColor: c.blueTint,
      contentPadding: const EdgeInsets.symmetric(horizontal: BrandSpacing.lg),
      minVerticalPadding: BrandSpacing.sm,
      shape: const RoundedRectangleBorder(borderRadius: radiusMd),
    ),

    expansionTileTheme: ExpansionTileThemeData(
      iconColor: c.secondaryText,
      collapsedIconColor: c.secondaryText,
      textColor: c.text,
      collapsedTextColor: c.text,
      shape: Border(),
      collapsedShape: Border(),
    ),

    dividerTheme: DividerThemeData(
      color: c.border,
      thickness: 1,
      space: BrandSpacing.lg + 1,
    ),

    // Buttons. Main action: solid electric blue. Others: outlined or text.
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(buttonPadding),
        minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
        shape: const WidgetStatePropertyAll(buttonShape),
        textStyle: WidgetStatePropertyAll(buttonText),
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return c.surfaceMuted;
          }
          if (states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.hovered)) {
            return BrandColors.blueDark;
          }
          return BrandColors.action;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? c.disabledText
              : BrandColors.white,
        ),
        overlayColor: const WidgetStatePropertyAll(Color(0x14FFFFFF)),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        padding: buttonPadding,
        minimumSize: const Size(64, 44),
        shape: buttonShape,
        textStyle: buttonText,
        elevation: 0,
        backgroundColor: c.surface,
        foregroundColor: c.accent,
        side: BorderSide(color: c.border),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(buttonPadding),
        minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
        shape: const WidgetStatePropertyAll(buttonShape),
        textStyle: WidgetStatePropertyAll(buttonText),
        // White inside, so they read as buttons on the light grey page.
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? Colors.transparent
              : c.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? c.disabledText : c.text,
        ),
        iconColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? c.disabledText
              : c.secondaryText,
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? c.border
                : c.borderStrong,
          ),
        ),
        overlayColor: WidgetStatePropertyAll(c.text.withValues(alpha: 0.04)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.accent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        minimumSize: const Size(48, 40),
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: c.secondaryText),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: BrandColors.action,
      foregroundColor: BrandColors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: radiusLg),
    ),

    // Text fields: white with a visible grey edge, blue when typing.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      isDense: false,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: BrandSpacing.md + 2,
        vertical: BrandSpacing.md + 2,
      ),
      labelStyle: text.bodyMedium?.copyWith(color: c.secondaryText),
      floatingLabelStyle: text.bodyMedium?.copyWith(
        color: c.accent,
        fontWeight: FontWeight.w500,
      ),
      hintStyle: text.bodyMedium?.copyWith(color: c.hintText),
      helperStyle: text.bodySmall,
      errorStyle: text.bodySmall?.copyWith(color: c.danger),
      prefixIconColor: c.secondaryText,
      suffixIconColor: c.secondaryText,
      border: field(c.fieldBorder),
      enabledBorder: field(c.fieldBorder),
      focusedBorder: field(c.accent, 1.6),
      errorBorder: field(c.danger),
      focusedErrorBorder: field(c.danger, 1.6),
      disabledBorder: field(c.border),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: text.bodyLarge,
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surface),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: radiusMd),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: shadow.withValues(alpha: 0.25),
      textStyle: text.bodyMedium,
      shape: RoundedRectangleBorder(
        borderRadius: radiusMd,
        side: BorderSide(color: c.border),
      ),
    ),

    // Chips (filters, choices): light grey, blue tint when picked.
    chipTheme: ChipThemeData(
      backgroundColor: c.surface,
      selectedColor: c.blueTint,
      disabledColor: c.surfaceMuted,
      checkmarkColor: c.accent,
      labelStyle: text.labelLarge?.copyWith(
        color: c.text,
        fontWeight: FontWeight.w500,
      ),
      secondaryLabelStyle: text.labelLarge?.copyWith(color: c.accent),
      side: BorderSide(color: c.borderStrong),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(BrandRadius.sm)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    ),
    // Toggles like LCM | SCM or week | month: same corners and height as
    // the other buttons, light blue behind the picked one.
    segmentedButtonTheme: SegmentedButtonThemeData(
      selectedIcon: const Icon(Icons.check, size: 18),
      style: ButtonStyle(
        textStyle: WidgetStatePropertyAll(text.labelLarge),
        minimumSize: const WidgetStatePropertyAll(Size(48, 40)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: BrandSpacing.md),
        ),
        visualDensity: VisualDensity.standard,
        shape: const WidgetStatePropertyAll(buttonShape),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? c.blueTint : c.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return c.disabledText;
          }
          return states.contains(WidgetState.selected) ? c.accent : c.text;
        }),
        iconColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? c.accent
              : c.secondaryText,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: c.borderStrong)),
        overlayColor: WidgetStatePropertyAll(
          BrandColors.blue.withValues(alpha: 0.06),
        ),
      ),
    ),

    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? BrandColors.action
            : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(BrandColors.white),
      side: BorderSide(color: c.fieldBorder, width: 1.6),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
    ),
    radioTheme: RadioThemeData(fillColor: WidgetStatePropertyAll(c.accent)),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? BrandColors.white
            : c.secondaryText,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? BrandColors.action
            : c.surfaceMuted,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? BrandColors.action
            : c.fieldBorder,
      ),
    ),

    // Pop-ups and sheets: white, rounded, soft shadow.
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: shadow.withValues(alpha: 0.3),
      shape: const RoundedRectangleBorder(borderRadius: radiusXl),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: c.surface,
      showDragHandle: true,
      dragHandleColor: c.borderStrong,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BrandRadius.xl),
        ),
      ),
    ),

    // Messages at the bottom of the screen: navy with a cyan action.
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.floating,
      contentTextStyle: text.bodyMedium?.copyWith(color: BrandColors.white),
      actionTextColor: BrandColors.cyan,
      behavior: SnackBarBehavior.floating,
      elevation: 4,
      shape: const RoundedRectangleBorder(borderRadius: radiusMd),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.floating,
        borderRadius: BorderRadius.all(Radius.circular(6)),
      ),
      textStyle: text.labelMedium?.copyWith(color: BrandColors.white),
      waitDuration: const Duration(milliseconds: 400),
    ),
    badgeTheme: const BadgeThemeData(
      backgroundColor: BrandColors.danger,
      textColor: BrandColors.white,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.surfaceMuted,
      circularTrackColor: Colors.transparent,
    ),
    dataTableTheme: DataTableThemeData(
      headingRowColor: WidgetStatePropertyAll(c.surfaceMuted),
      headingTextStyle: text.labelLarge?.copyWith(color: c.secondaryText),
      dataTextStyle: text.bodyMedium,
      dividerThickness: 1,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionColor: BrandColors.blue.withValues(alpha: dark ? 0.45 : 0.2),
      selectionHandleColor: c.accent,
    ),
    iconTheme: IconThemeData(color: c.secondaryText),
  );
}
