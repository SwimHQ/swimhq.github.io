import 'dart:convert';

import 'package:swimbase/warm_up.dart';

import 'pretend_supabase.dart';

/// A made-up warm-up for tests.
const sampleWarmUp = WarmUp(
  title: 'Sample warm-up',
  shortMinutes: 5,
  parts: [
    (
      title: 'Warm up',
      minutes: 2,
      moves: [
        WarmUpMove('Skips on the spot', '40 s', short: true),
        WarmUpMove('High knees, then heel kicks', '20 s each'),
      ],
    ),
    (
      title: 'Open up',
      minutes: 6,
      moves: [
        WarmUpMove('Arm circles', '10 each way', short: true),
        WarmUpMove('Body wave', '8'),
      ],
    ),
  ],
  notes: [('Before a race', 'Short version')],
  safety: 'Stop if anything hurts.',
);

/// The pretend club has [warmUp].
void saveSampleWarmUp([WarmUp warmUp = sampleWarmUp]) =>
    tables['club_warm_ups'] = [
      {'content': jsonDecode(jsonEncode(warmUp.toJson()))},
    ];
