import 'package:material_ui/material_ui.dart';

import 'brand_colors.dart';
import 'brand_tokens.dart';

/// The app's look, built from the SwimHQ design tokens.
///
/// Light and calm: a light grey page, white cards with a thin border,
/// navy text, and electric blue only for things you can tap or that are
/// selected. Every button, field, card, dialog and tab in the app picks
/// its style up from here, so screens don't set colours themselves.
ThemeData brandTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: BrandColors.blue,
        brightness: Brightness.light,
      ).copyWith(
        primary: BrandColors.blue,
        onPrimary: BrandColors.white,
        primaryContainer: BrandColors.blueTint,
        onPrimaryContainer: const Color(0xFF00336B),
        secondary: BrandColors.navy,
        onSecondary: BrandColors.white,
        secondaryContainer: BrandColors.blueTint,
        onSecondaryContainer: BrandColors.navy,
        tertiary: const Color(0xFF00A6BF),
        surface: BrandColors.surface,
        onSurface: BrandColors.text,
        onSurfaceVariant: BrandColors.secondaryText,
        surfaceContainerLowest: BrandColors.white,
        surfaceContainerLow: const Color(0xFFF8FAFC),
        surfaceContainer: BrandColors.lightBackground,
        surfaceContainerHigh: BrandColors.surfaceMuted,
        surfaceContainerHighest: const Color(0xFFE5EAF0),
        outline: BrandColors.borderStrong,
        outlineVariant: BrandColors.border,
        error: BrandColors.danger,
        onError: BrandColors.white,
        inverseSurface: BrandColors.navy,
        onInverseSurface: BrandColors.white,
        inversePrimary: BrandColors.cyan,
        shadow: BrandColors.navy,
        scrim: BrandColors.navy,
        surfaceTint: Colors.transparent,
      );

  final text = BrandType.textTheme();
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
    scaffoldBackgroundColor: BrandColors.lightBackground,
    canvasColor: BrandColors.lightBackground,
    dividerColor: BrandColors.border,
    splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,
    visualDensity: VisualDensity.standard,

    // Top bar: white with a thin line under it, so the logo stands out.
    appBarTheme: AppBarTheme(
      backgroundColor: BrandColors.surface,
      foregroundColor: BrandColors.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: BrandSpacing.lg,
      titleTextStyle: text.titleLarge,
      iconTheme: const IconThemeData(color: BrandColors.text, size: 22),
      actionsIconTheme: const IconThemeData(
        color: BrandColors.secondaryText,
        size: 22,
      ),
      shape: const Border(bottom: BorderSide(color: BrandColors.border)),
    ),

    // Tabs: navy text, electric blue for the selected one.
    tabBarTheme: TabBarThemeData(
      labelColor: BrandColors.blue,
      unselectedLabelColor: BrandColors.secondaryText,
      labelStyle: text.labelLarge,
      unselectedLabelStyle: text.labelLarge?.copyWith(
        fontWeight: FontWeight.w500,
      ),
      indicatorColor: BrandColors.blue,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: BrandColors.border,
      overlayColor: WidgetStatePropertyAll(
        BrandColors.blue.withValues(alpha: 0.06),
      ),
    ),

    // Bottom bar: white, blue pill behind the selected item.
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: BrandColors.surface,
      surfaceTintColor: Colors.transparent,
      // A faint shadow keeps the bar apart from the page above it.
      elevation: 2,
      shadowColor: BrandColors.navy.withValues(alpha: 0.25),
      height: 68,
      indicatorColor: BrandColors.blueTint,
      indicatorShape: const StadiumBorder(),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelMedium?.copyWith(
          color: states.contains(WidgetState.selected)
              ? BrandColors.blue
              : BrandColors.secondaryText,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? BrandColors.blue
              : BrandColors.secondaryText,
        ),
      ),
    ),

    // Cards: white, thin border, no heavy shadow.
    cardTheme: const CardThemeData(
      color: BrandColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.symmetric(vertical: BrandSpacing.xs + 2),
      shape: RoundedRectangleBorder(
        borderRadius: radiusLg,
        side: BorderSide(color: BrandColors.border),
      ),
      clipBehavior: Clip.antiAlias,
    ),

    listTileTheme: ListTileThemeData(
      iconColor: BrandColors.secondaryText,
      textColor: BrandColors.text,
      titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      subtitleTextStyle: text.bodyMedium?.copyWith(
        color: BrandColors.secondaryText,
      ),
      leadingAndTrailingTextStyle: text.bodyMedium,
      selectedColor: BrandColors.blue,
      selectedTileColor: BrandColors.blueTint,
      contentPadding: const EdgeInsets.symmetric(horizontal: BrandSpacing.lg),
      minVerticalPadding: BrandSpacing.sm,
      shape: const RoundedRectangleBorder(borderRadius: radiusMd),
    ),

    expansionTileTheme: const ExpansionTileThemeData(
      iconColor: BrandColors.secondaryText,
      collapsedIconColor: BrandColors.secondaryText,
      textColor: BrandColors.text,
      collapsedTextColor: BrandColors.text,
      shape: Border(),
      collapsedShape: Border(),
    ),

    dividerTheme: const DividerThemeData(
      color: BrandColors.border,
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
            return BrandColors.surfaceMuted;
          }
          if (states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.hovered)) {
            return BrandColors.blueDark;
          }
          return BrandColors.blue;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? BrandColors.disabledText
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
        backgroundColor: BrandColors.surface,
        foregroundColor: BrandColors.blue,
        side: const BorderSide(color: BrandColors.border),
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
              : BrandColors.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? BrandColors.disabledText
              : BrandColors.text,
        ),
        iconColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? BrandColors.disabledText
              : BrandColors.secondaryText,
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? BrandColors.border
                : BrandColors.borderStrong,
          ),
        ),
        overlayColor: WidgetStatePropertyAll(
          BrandColors.navy.withValues(alpha: 0.04),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: BrandColors.blue,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        minimumSize: const Size(48, 40),
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: BrandColors.secondaryText),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: BrandColors.blue,
      foregroundColor: BrandColors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: radiusLg),
    ),

    // Text fields: white with a visible grey edge, blue when typing.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: BrandColors.surface,
      isDense: false,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: BrandSpacing.md + 2,
        vertical: BrandSpacing.md + 2,
      ),
      labelStyle: text.bodyMedium?.copyWith(color: BrandColors.secondaryText),
      floatingLabelStyle: text.bodyMedium?.copyWith(
        color: BrandColors.blue,
        fontWeight: FontWeight.w500,
      ),
      hintStyle: text.bodyMedium?.copyWith(color: BrandColors.disabledText),
      helperStyle: text.bodySmall,
      errorStyle: text.bodySmall?.copyWith(color: BrandColors.danger),
      prefixIconColor: BrandColors.secondaryText,
      suffixIconColor: BrandColors.secondaryText,
      border: field(BrandColors.borderStrong),
      enabledBorder: field(BrandColors.borderStrong),
      focusedBorder: field(BrandColors.blue, 1.6),
      errorBorder: field(BrandColors.danger),
      focusedErrorBorder: field(BrandColors.danger, 1.6),
      disabledBorder: field(BrandColors.border),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: text.bodyLarge,
      menuStyle: const MenuStyle(
        backgroundColor: WidgetStatePropertyAll(BrandColors.surface),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: radiusMd),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: BrandColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: BrandColors.navy.withValues(alpha: 0.25),
      textStyle: text.bodyMedium,
      shape: const RoundedRectangleBorder(
        borderRadius: radiusMd,
        side: BorderSide(color: BrandColors.border),
      ),
    ),

    // Chips (filters, choices): light grey, blue tint when picked.
    chipTheme: ChipThemeData(
      backgroundColor: BrandColors.surface,
      selectedColor: BrandColors.blueTint,
      disabledColor: BrandColors.surfaceMuted,
      checkmarkColor: BrandColors.blue,
      labelStyle: text.labelLarge?.copyWith(
        color: BrandColors.text,
        fontWeight: FontWeight.w500,
      ),
      secondaryLabelStyle: text.labelLarge?.copyWith(color: BrandColors.blue),
      side: const BorderSide(color: BrandColors.borderStrong),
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
          (states) => states.contains(WidgetState.selected)
              ? BrandColors.blueTint
              : BrandColors.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return BrandColors.disabledText;
          }
          return states.contains(WidgetState.selected)
              ? BrandColors.blue
              : BrandColors.text;
        }),
        iconColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? BrandColors.blue
              : BrandColors.secondaryText,
        ),
        side: const WidgetStatePropertyAll(
          BorderSide(color: BrandColors.borderStrong),
        ),
        overlayColor: WidgetStatePropertyAll(
          BrandColors.blue.withValues(alpha: 0.06),
        ),
      ),
    ),

    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? BrandColors.blue
            : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(BrandColors.white),
      side: const BorderSide(color: BrandColors.borderStrong, width: 1.6),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
    ),
    radioTheme: const RadioThemeData(
      fillColor: WidgetStatePropertyAll(BrandColors.blue),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? BrandColors.white
            : BrandColors.secondaryText,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? BrandColors.blue
            : BrandColors.surfaceMuted,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? BrandColors.blue
            : BrandColors.borderStrong,
      ),
    ),

    // Pop-ups and sheets: white, rounded, soft shadow.
    dialogTheme: DialogThemeData(
      backgroundColor: BrandColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: BrandColors.navy.withValues(alpha: 0.3),
      shape: const RoundedRectangleBorder(borderRadius: radiusXl),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: BrandColors.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: BrandColors.surface,
      showDragHandle: true,
      dragHandleColor: BrandColors.borderStrong,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(BrandRadius.xl),
        ),
      ),
    ),

    // Messages at the bottom of the screen: navy with a cyan action.
    snackBarTheme: SnackBarThemeData(
      backgroundColor: BrandColors.navy,
      contentTextStyle: text.bodyMedium?.copyWith(color: BrandColors.white),
      actionTextColor: BrandColors.cyan,
      behavior: SnackBarBehavior.floating,
      elevation: 4,
      shape: const RoundedRectangleBorder(borderRadius: radiusMd),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: const BoxDecoration(
        color: BrandColors.navy,
        borderRadius: BorderRadius.all(Radius.circular(6)),
      ),
      textStyle: text.labelMedium?.copyWith(color: BrandColors.white),
      waitDuration: const Duration(milliseconds: 400),
    ),
    badgeTheme: const BadgeThemeData(
      backgroundColor: BrandColors.danger,
      textColor: BrandColors.white,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: BrandColors.blue,
      linearTrackColor: BrandColors.surfaceMuted,
      circularTrackColor: Colors.transparent,
    ),
    dataTableTheme: DataTableThemeData(
      headingRowColor: const WidgetStatePropertyAll(BrandColors.surfaceMuted),
      headingTextStyle: text.labelLarge?.copyWith(
        color: BrandColors.secondaryText,
      ),
      dataTextStyle: text.bodyMedium,
      dividerThickness: 1,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: BrandColors.blue,
      selectionColor: BrandColors.blue.withValues(alpha: 0.2),
      selectionHandleColor: BrandColors.blue,
    ),
    iconTheme: const IconThemeData(color: BrandColors.secondaryText),
  );
}
