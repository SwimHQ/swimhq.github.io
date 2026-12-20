import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/time_checks.dart';

// Made-up swimmers and meets.
var _n = 0;
CheckedTime _t(
  int cs,
  String date, {
  String swimmer = 'a',
  String course = 'lcm',
  String stroke = 'free',
  int distance = 50,
  String meet = 'Sample Open 2026',
  String? end,
  String? upload = 'u1',
  bool ok = false,
}) => CheckedTime(
  id: 't${_n++}',
  swimmerId: swimmer,
  course: course,
  stroke: stroke,
  distance: distance,
  timeCs: cs,
  meetName: meet,
  date: DateTime.parse(date),
  endDate: end == null ? null : DateTime.parse(end),
  importId: upload,
  checkedOk: ok,
);

void main() {
  test('normal improvement is not listed', () {
    final issues = findTimeIssues([
      _t(3500, '2026-01-10', meet: 'Meet A'),
      _t(3300, '2026-03-10', meet: 'Meet B'),
      _t(3150, '2026-06-10', meet: 'Meet C'),
      _t(3190, '2026-08-10', meet: 'Meet D'),
    ]);
    expect(issues, isEmpty);
  });

  test('faster than the world record', () {
    final issues = findTimeIssues([_t(1850, '2026-01-10')]);
    expect(issues.single.problem, TimeProblem.fasterThanWorldRecord);
  });

  test('a typing mistake much faster than every later swim', () {
    final wrong = _t(2613, '2026-03-10', meet: 'Meet B');
    final issues = findTimeIssues([
      _t(3100, '2026-01-10', meet: 'Meet A'),
      wrong,
      _t(3080, '2026-05-10', meet: 'Meet C'),
      _t(3060, '2026-07-10', meet: 'Meet D'),
    ]);
    expect(issues.single.time, wrong);
    expect(issues.single.problem, TimeProblem.muchFasterThanLater);
    expect(issues.single.other!.timeCs, 3060);
  });

  test('a relay split saved as a 50 is much slower than the best', () {
    final wrong = _t(10035, '2025-07-26', meet: 'Meet A');
    final issues = findTimeIssues([
      wrong,
      _t(5002, '2025-08-10', meet: 'Meet B'),
      _t(4800, '2026-02-10', meet: 'Meet C'),
    ]);
    expect(issues.single.time, wrong);
    expect(issues.single.problem, TimeProblem.muchSlower);
  });

  test('two uploads of the same meet that disagree are both listed', () {
    final drive = _t(
      15116,
      '2026-09-01',
      distance: 200,
      meet: 'FCAAF Age Group Long Course Swim Meet 2026',
      end: '2026-09-30',
      upload: 'drive',
    );
    final report = _t(
      13388,
      '2026-09-19',
      distance: 200,
      meet: 'FCAAF AGE GROUP LONG COURSE SWIM MEET 2026',
      upload: 'report',
    );
    final issues = findTimeIssues([drive, report]);
    expect(issues.map((i) => i.problem).toSet(), {TimeProblem.uploadsDisagree});
    expect(issues.map((i) => i.time).toSet(), {drive, report});
  });

  test('prelims and finals from one upload are fine', () {
    final issues = findTimeIssues([
      _t(3936, '2026-09-19', upload: 'u1'),
      _t(2935, '2026-09-19', upload: 'u1'),
    ]);
    expect(
      issues.where((i) => i.problem == TimeProblem.uploadsDisagree),
      isEmpty,
    );
  });

  test('a time both uploads have is not listed', () {
    final issues = findTimeIssues([
      _t(2975, '2026-09-01', end: '2026-09-30', upload: 'drive'),
      _t(2975, '2026-09-19', upload: 'report'),
      _t(3936, '2026-09-19', upload: 'report'), // the prelim
    ]);
    // The prelim isn't in the other upload, so it is listed; the final is not.
    expect(issues.map((i) => i.time.timeCs), [3936]);
  });

  test('different meets in the same month are not compared', () {
    final issues = findTimeIssues([
      _t(
        4032,
        '2026-08-01',
        end: '2026-08-31',
        meet: 'MILO Interschool NCR',
        upload: 'x',
      ),
      _t(4250, '2026-08-15', meet: 'PAI 10U ABC Leg 2', upload: 'y'),
    ]);
    expect(issues, isEmpty);
    expect(
      sameMeetName(
        'PAI ABC Short Course Leg 1 2026',
        'PAI ABC SHORT COURSE LEG 1 2026',
      ),
      isTrue,
    );
    expect(
      sameMeetName(
        'PAI ABC Short Course Leg 1 2026',
        'PAI ABC Short Course Leg 2 2026',
      ),
      isFalse,
    );
  });

  test('a time a coach marked as right is not listed again', () {
    final issues = findTimeIssues([_t(1850, '2026-01-10', ok: true)]);
    expect(issues, isEmpty);
  });

  test('other swimmers, events and courses are kept apart', () {
    final issues = findTimeIssues([
      _t(3000, '2026-01-10', swimmer: 'a', meet: 'Meet A'),
      _t(5000, '2026-02-10', swimmer: 'b', meet: 'Meet B'),
      _t(5000, '2026-02-10', swimmer: 'a', stroke: 'back', meet: 'Meet B'),
      _t(3400, '2026-02-10', swimmer: 'a', course: 'scm', meet: 'Meet B'),
    ]);
    expect(issues, isEmpty);
  });
}
