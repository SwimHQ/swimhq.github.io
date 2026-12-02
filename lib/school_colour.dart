import 'package:material_ui/material_ui.dart';

/// Colours a school can pick for its pages.
const schoolColours = <String, String>{
  '#007BFF': 'Blue',
  '#0B1220': 'Navy',
  '#00A3B4': 'Teal',
  '#0B7A3E': 'Green',
  '#C62828': 'Red',
  '#8E1B3A': 'Maroon',
  '#E65100': 'Orange',
  '#F2B705': 'Gold',
  '#6A1B9A': 'Purple',
  '#455A64': 'Grey',
};

/// "#0B7A3E" -> Color, or null when it isn't a #RRGGBB colour.
Color? parseHexColour(String? hex) {
  if (hex == null || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) return null;
  return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
}

/// [base] re-coloured around [colour], keeping light or dark mode.
ThemeData schoolTheme(ThemeData base, Color? colour) {
  if (colour == null) return base;
  return base.copyWith(
    colorScheme: ColorScheme.fromSeed(
      seedColor: colour,
      brightness: base.brightness,
    ),
  );
}

/// Lets a school admin pick the school's colour. Returns the hex, '' for
/// "no colour" (use the app's colours), or null when cancelled.
Future<String?> pickSchoolColour(BuildContext context, String? current) {
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('School colour'),
      content: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final e in schoolColours.entries)
            Tooltip(
              message: e.value,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.pop(context, e.key),
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: parseHexColour(e.key),
                  child: current?.toUpperCase() == e.key
                      ? const Icon(Icons.check, color: Colors.white)
                      : null,
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Use SwimHQ colours'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}
