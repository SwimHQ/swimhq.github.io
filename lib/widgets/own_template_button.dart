import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../export/export.dart';
import '../export/report_doc.dart' show docxMimeType;
import '../export/word_template.dart' show TemplateException;
import '../report_templates.dart';

/// Downloads a report in the club's own Word template. Shows nothing when
/// the club has none.
class OwnTemplateButton extends StatefulWidget {
  const OwnTemplateButton({
    super.key,
    required this.clubId,
    required this.kind,
    required this.fileName,
    required this.fill,
  });
  final String clubId;
  final TemplateKind kind;
  final String fileName;
  final Uint8List Function(Uint8List template) fill;

  @override
  State<OwnTemplateButton> createState() => _OwnTemplateButtonState();
}

class _OwnTemplateButtonState extends State<OwnTemplateButton> {
  bool _has = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    try {
      final templates = await ReportTemplates.load(widget.clubId);
      if (mounted) setState(() => _has = templates.containsKey(widget.kind));
    } catch (_) {
      // SwimHQ's own report is still there.
    }
  }

  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final template = await ReportTemplates.file(widget.clubId, widget.kind);
      await saveBytesFile(widget.fileName, widget.fill(template), docxMimeType);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_say(e))));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _has
      ? FilledButton.tonalIcon(
          onPressed: _busy ? null : _download,
          icon: const Icon(Icons.description_outlined),
          label: Text(_busy ? 'Making it...' : 'Our own template (Word)'),
        )
      : const SizedBox.shrink();
}

String _say(Object e) => e is TemplateException
    ? e.message
    : 'Could not make the report. Please try again.';
