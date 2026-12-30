import 'package:material_ui/material_ui.dart';

import '../club_logo/club_logo.dart';
import '../export/export.dart';
import '../export/report_doc.dart';
import '../improvement_rule.dart';
import '../last_meet.dart';
import '../meet_report.dart';
import '../settings/settings_button.dart';
import '../widgets/brand_parts.dart';
import '../widgets/common.dart';
import '../widgets/report_view.dart';

/// The team's report of the last meet, for parents to read: the same
/// Team Performance Report coaches make, with a button to save it as a
/// PDF. (What a coach types in by hand, like the overall ranking, is not
/// saved, so it isn't here.)
class LastMeetReportScreen extends StatefulWidget {
  const LastMeetReportScreen({
    super.key,
    required this.clubId,
    required this.clubName,
  });
  final String clubId;
  final String clubName;

  @override
  State<LastMeetReportScreen> createState() => _LastMeetReportScreenState();
}

class _LastMeetReportScreenState extends State<LastMeetReportScreen> {
  late Future<({LastMeet meet, ReportDoc doc})?> _report = _load();

  Future<({LastMeet meet, ReportDoc doc})?> _load() async {
    final (found, logos, rule) = await (
      loadLastMeetReport(widget.clubId),
      ClubLogos.forReports(widget.clubId),
      loadImprovementRule(widget.clubId),
    ).wait;
    if (found == null || found.swims.isEmpty) return null;
    final meet = found.meet;
    return (
      meet: meet,
      doc: MeetReport(
        teamName: widget.clubName,
        meetName: meet.name,
        start: meet.start,
        end: meet.end,
        swims: found.swims,
        logo: logos.club,
        schoolLogo: logos.school,
        rule: rule,
      ).toDoc(),
    );
  }

  Future<void> _save(ReportDoc doc) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await printHtml(reportToHtml(doc));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not save the report. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: const [TopBarEnd()],
      title: const Text('Meet report'),
    ),
    body: FutureBuilder(
      future: _report,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done ||
            snapshot.hasError) {
          return LoadState(
            error: snapshot.connectionState == ConnectionState.done
                ? snapshot.error
                : null,
            onRetry: () => setState(() {
              _report = _load();
            }),
          );
        }
        final report = snapshot.data;
        if (report == null) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('There is no meet report to show right now.'),
            ),
          );
        }
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  report.meet.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(report.meet.when, style: quietText(context)),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(tapHeight, tapHeight),
                    ),
                    onPressed: () => _save(report.doc),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Save as PDF'),
                  ),
                ),
                const SizedBox(height: 16),
                ReportView(doc: report.doc),
              ],
            ),
          ),
        );
      },
    ),
  );
}
