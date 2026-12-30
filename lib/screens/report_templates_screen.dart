import 'package:flutter/foundation.dart' show Uint8List, visibleForTesting;
import 'package:material_ui/material_ui.dart';

import '../club_logo/image_picker_io.dart'
    if (dart.library.js_interop) '../club_logo/image_picker_web.dart'
    as picker;
import '../export/export.dart';
import '../export/report_doc.dart' show docxMimeType;
import '../export/word_template.dart' show TemplateException;
import '../logic.dart';
import '../report_templates.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';

/// Opens the phone's or browser's file picker. Tests put their own here.
@visibleForTesting
Future<({String name, Uint8List bytes})?> Function() pickTemplate =
    picker.pickWordFile;

/// "Report templates" (from the coach's side menu). The head coach uploads
/// the club's own Word files; other coaches can look.
class ReportTemplatesScreen extends StatefulWidget {
  const ReportTemplatesScreen({
    super.key,
    required this.clubId,
    required this.canEdit,
  });
  final String clubId;
  final bool canEdit;

  @override
  State<ReportTemplatesScreen> createState() => _ReportTemplatesScreenState();
}

class _ReportTemplatesScreenState extends State<ReportTemplatesScreen> {
  late Future<Map<TemplateKind, TemplateInfo>> _saved = _load();

  /// The report being changed now.
  TemplateKind? _busy;

  /// What is wrong with the file picked last.
  ({TemplateKind kind, String message})? _problem;

  Future<Map<TemplateKind, TemplateInfo>> _load() =>
      ReportTemplates.load(widget.clubId);

  /// Runs [change] while the report's buttons wait, then shows the news.
  Future<void> _change(
    TemplateKind kind,
    Future<void> Function() change,
    String done,
  ) async {
    setState(() {
      _busy = kind;
      _problem = null;
    });
    String? problem;
    final ok = await runAction(context, () async {
      try {
        await change();
      } on TemplateException catch (e) {
        problem = e.message;
      }
    });
    if (!mounted) return;
    if (ok && problem == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    }
    setState(() {
      _busy = null;
      if (problem != null) _problem = (kind: kind, message: problem!);
      if (ok && problem == null) _saved = _load();
    });
  }

  Future<void> _upload(TemplateKind kind) async {
    final file = await pickTemplate();
    if (file == null || !mounted) return;
    await _change(
      kind,
      () => ReportTemplates.save(widget.clubId, kind, file.name, file.bytes),
      '${kind.title} template saved.',
    );
  }

  Future<void> _remove(TemplateKind kind) async {
    final yes = await confirm(
      context,
      title: 'Remove this template?',
      message:
          'SwimHQ\'s own report stays. You can upload your template again '
          'any time.',
      yes: 'Remove',
    );
    if (!yes || !mounted) return;
    await _change(
      kind,
      () => ReportTemplates.remove(widget.clubId, kind),
      '${kind.title} template removed.',
    );
  }

  Future<void> _download(String name, Future<Uint8List> Function() file) =>
      runAction(
        context,
        () async => saveBytesFile(name, await file(), docxMimeType),
      );

  Widget _card(TemplateKind kind, TemplateInfo? info) {
    final waiting = _busy != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TitledCard(
        title: kind.title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              info == null
                  ? 'No template yet'
                  : '${info.fileName}, uploaded ${formatDate(info.uploaded)}',
            ),
            if (_problem?.kind == kind) ...[
              const SizedBox(height: 8),
              Text(
                _problem!.message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.canEdit)
                  FilledButton.icon(
                    onPressed: waiting ? null : () => _upload(kind),
                    icon: const Icon(Icons.upload_file),
                    label: Text(
                      _busy == kind
                          ? 'Working...'
                          : info == null
                          ? 'Upload Word file'
                          : 'Upload a new one',
                    ),
                  ),
                OutlinedButton(
                  onPressed: () => _download(
                    '${kind.title} example.docx',
                    () async => exampleTemplate(kind),
                  ),
                  child: const Text('Get an example'),
                ),
                if (info != null)
                  OutlinedButton(
                    onPressed: () => _download(
                      info.fileName,
                      () => ReportTemplates.file(widget.clubId, kind),
                    ),
                    child: const Text('Download yours'),
                  ),
                if (info != null && widget.canEdit)
                  TextButton(
                    onPressed: waiting ? null : () => _remove(kind),
                    child: const Text('Remove'),
                  ),
              ],
            ),
            Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                title: const Text('Spots you can use'),
                children: [
                  _spots('Anywhere', kind.spots.anywhere),
                  if (kind.spots.pageOnly.isNotEmpty)
                    _spots(
                      'On the page, not in the header or footer',
                      kind.spots.pageOnly,
                    ),
                  for (final MapEntry(key: title, value: names)
                      in kind.spots.lists.entries)
                    _spots('In a table row. $title', names),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _spots(String title, Map<String, String> names) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        for (final MapEntry(key: name, value: what) in names.entries)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText('{{$name}}'),
                Text(what, style: quietText(context)),
              ],
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Report templates'),
      actions: const [TopBarEnd()],
    ),
    body: FutureBuilder<Map<TemplateKind, TemplateInfo>>(
      future: _saved,
      builder: (context, snapshot) {
        final saved = snapshot.data;
        if (saved == null) {
          return LoadState(
            error: snapshot.connectionState == ConnectionState.done
                ? snapshot.error
                : null,
            onRetry: () => setState(() => _saved = _load()),
          );
        }
        return PageWidth(
          maxWidth: 560,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Use your own Word file for your reports. Type spots like '
                '{{club name}} where SwimHQ should write. The easiest start '
                'is the example: open it in Word, add your logo and colours, '
                'and upload it here.',
              ),
              const SizedBox(height: 8),
              Text(
                'It then shows as "Our own template" when a coach makes the '
                'report. SwimHQ\'s own report stays too.',
                style: quietText(context),
              ),
              const SizedBox(height: 16),
              for (final kind in TemplateKind.values) _card(kind, saved[kind]),
              if (!widget.canEdit)
                Text(
                  'The head coach can change these.',
                  style: quietText(context),
                ),
            ],
          ),
        );
      },
    ),
  );
}
