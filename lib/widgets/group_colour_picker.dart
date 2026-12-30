import 'package:material_ui/material_ui.dart';

import '../brand/brand_colors.dart';
import '../logic.dart' show readHexColour;
import 'common.dart';

/// "#1A2B3C" for a colour the coach mixed.
String hexColour(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// The colours for a group: the ready-made ones, and one the coach mixes.
/// Tapping the picked colour again takes it off.
class GroupColourPicker extends StatelessWidget {
  const GroupColourPicker({
    super.key,
    required this.colour,
    required this.onChanged,
  });

  /// A name from [groupColours], "#1A2B3C", or null.
  final String? colour;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final own = groupColours.containsKey(colour) ? null : groupColour(colour);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in groupColours.entries)
              _dot(
                entry.key,
                entry.value,
                picked: colour == entry.key,
                onTap: () => onChanged(colour == entry.key ? null : entry.key),
              ),
            if (own != null)
              _dot(
                'Your own colour',
                own,
                picked: true,
                onTap: () => onChanged(null),
              ),
          ],
        ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: () async {
            final mixed = await showDialog<String>(
              context: context,
              builder: (_) => _MixDialog(start: groupColour(colour)),
            );
            if (mixed != null) onChanged(mixed);
          },
          icon: const Icon(Icons.palette_outlined),
          label: Text(own == null ? 'Mix your own colour' : 'Change it'),
        ),
      ],
    );
  }

  Widget _dot(
    String name,
    Color colour, {
    required bool picked,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    selected: picked,
    child: Tooltip(
      message: name,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: CircleAvatar(
          radius: 16,
          backgroundColor: colour,
          child: picked
              ? Icon(
                  Icons.check,
                  size: 18,
                  color: colour.computeLuminance() > 0.35
                      ? Colors.black
                      : Colors.white,
                )
              : null,
        ),
      ),
    ),
  );
}

/// Three sliders and a box for a colour code. Gives back "#1A2B3C".
class _MixDialog extends StatefulWidget {
  const _MixDialog({this.start});
  final Color? start;

  @override
  State<_MixDialog> createState() => _MixDialogState();
}

class _MixDialogState extends State<_MixDialog> {
  late HSVColor _mix = HSVColor.fromColor(widget.start ?? BrandColors.blue);
  late final _code = TextEditingController(text: hexColour(_mix.toColor()));

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _slide(HSVColor mix) => setState(() {
    _mix = mix;
    _code.text = hexColour(mix.toColor());
  });

  void _type(String text) => setState(() {
    final typed = readHexColour(text);
    if (typed != null) _mix = HSVColor.fromColor(Color(typed));
  });

  @override
  Widget build(BuildContext context) {
    final colour = _mix.toColor();
    final typed = readHexColour(_code.text);
    Widget slider(
      String label,
      double value,
      double max,
      HSVColor Function(double) change,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        Slider(
          label: label,
          value: value,
          max: max,
          activeColor: colour,
          onChanged: (v) => _slide(change(v)),
        ),
      ],
    );
    return AlertDialog(
      title: const Text('Mix your own colour'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 56,
              decoration: BoxDecoration(
                color: colour,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            const SizedBox(height: 16),
            // 359.9 and not 360: a full turn is red again.
            slider('Colour', _mix.hue.clamp(0, 359.9), 359.9, _mix.withHue),
            slider('Strength', _mix.saturation, 1, _mix.withSaturation),
            slider('Brightness', _mix.value, 1, _mix.withValue),
            const SizedBox(height: 8),
            TextField(
              controller: _code,
              maxLength: 7,
              decoration: InputDecoration(
                labelText: 'Or type your colour code',
                helperText: 'For example #0047AB',
                counterText: '',
                errorText: typed == null ? 'Use a code like #0047AB.' : null,
              ),
              onChanged: _type,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: typed == null
              ? null
              : () => Navigator.pop(context, hexColour(Color(typed))),
          child: const Text('Use this colour'),
        ),
      ],
    );
  }
}
