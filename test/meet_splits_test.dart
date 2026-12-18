import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/meet_splits.dart';

SplitSwim _swim({
  String race = '100 Free',
  String seed = '1:10.00',
  List<double?> splits = const [],
  int? length,
  String? relay,
}) => SplitSwim(
  id: 1,
  swimmerName: 'Ana Cruz',
  eventNumber: '301',
  ageGroup: 'Girls 10-11',
  race: race,
  heat: 3,
  lane: 4,
  seed: seed,
  session: 'DAY 1 AM',
  relayTeam: relay,
  splitLength: length,
  splits: [...splits],
);

void main() {
  test('reads typed times', () {
    expect(parseTypedTime('32.15'), 32.15);
    expect(parseTypedTime('1:05.3'), closeTo(65.3, 0.001));
    expect(parseTypedTime('1.05.32'), closeTo(65.32, 0.001));
    expect(parseTypedTime(''), isNull);
    expect(parseTypedTime('abc'), isNull);
    expect(secondsText(65.3), '1:05.30');
  });

  test('distances, split counts and laps', () {
    expect(_swim().distance, 100);
    expect(_swim(race: '200 Med Relay').distance, 50);
    expect(_swim(race: '50 Fly').defaultSplitLength, 25);
    expect(_swim(race: '1500 Free').defaultSplitLength, 100);
    expect(splitCount(100, 50), 2);
    expect(splitCount(50, 100), 1);
    final laps = lapTimes([33.1, 68.4]);
    expect(laps[0], closeTo(33.1, 0.001));
    expect(laps[1], closeTo(35.3, 0.001));
    expect(checkSplits([33.1, 30.0]), isNotNull);
    expect(checkSplits([33.1, null, 68.0]), isNull);
  });

  test('plus or minus the seed', () {
    expect(dropText(_swim(splits: [33.1, 68.42])), '−1.58');
    expect(dropText(_swim(splits: [36.0, 70.40])), '+0.40');
    expect(dropText(_swim(seed: 'NT', splits: [36.0, 70.40])), '');
    expect(dropText(_swim(race: '200 Med Relay', splits: [16.5, 34.1])), '');
  });

  test('report: landscape, one table per distance, only swims with splits', () {
    final html = splitsReportHtml(
      title: 'Meet - Splits Report',
      subtitle: 'Club',
      swims: [
        _swim(splits: [33.1, 68.42], length: 50),
        _swim(race: '50 Free', seed: '30.00', splits: [15.0, 31.2], length: 25),
        _swim(race: '200 Free'),
      ],
    );
    expect(html, contains('size:landscape'));
    expect(html, contains('100 m · splits every 50 m'));
    expect(html, contains('50 m · splits every 25 m'));
    expect(html, isNot(contains('200 m ·')));
    expect(html, contains('1:08.42'));
    expect(html, contains('<small>35.32</small>'));
  });
}
