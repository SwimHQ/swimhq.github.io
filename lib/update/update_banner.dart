import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'reload_stub.dart' if (dart.library.js_interop) 'reload_web.dart';

/// Which published version this is. The website build sets it to the
/// commit it was built from; it is empty when running locally.
const buildId = String.fromEnvironment('BUILD_ID');

/// Is the published version [latest] different from the one running?
bool isNewerBuild(String? latest, {String current = buildId}) {
  final l = latest?.trim() ?? '';
  return current.isNotEmpty && l.isNotEmpty && l != current;
}

/// Wraps the app on the website. When a new version has been published
/// it shows a bar at the bottom: "A new version is ready. Reload."
/// It checks when the app opens, every 5 minutes, and whenever the
/// browser tab comes back into view.
class UpdateBanner extends StatefulWidget {
  const UpdateBanner({super.key, required this.child});
  final Widget child;

  @override
  State<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends State<UpdateBanner> {
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  bool _updateReady = false;

  bool get _enabled => kIsWeb && buildId.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    _check();
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _check());
    _lifecycle = AppLifecycleListener(onResume: _check);
  }

  Future<void> _check() async {
    if (_updateReady) return;
    try {
      // The time on the end stops the browser using a saved copy.
      final url = Uri.base.resolve(
        'build-id.txt?t=${DateTime.now().millisecondsSinceEpoch}',
      );
      final res = await http.get(url);
      if (res.statusCode == 200 && isNewerBuild(res.body) && mounted) {
        setState(() => _updateReady = true);
      }
    } catch (_) {
      // Offline or similar: try again next time.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_updateReady) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(child: widget.child),
        Material(
          color: scheme.inverseSurface,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'A new version of SwimBase is ready.',
                      style: TextStyle(color: scheme.onInverseSurface),
                    ),
                  ),
                  FilledButton(
                    onPressed: reloadPage,
                    child: const Text('Reload'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
