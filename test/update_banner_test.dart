import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/update/update_banner.dart';

void main() {
  test('a different published version means an update is ready', () {
    expect(isNewerBuild('bbb\n', current: 'aaa'), isTrue);
    expect(isNewerBuild('aaa\n', current: 'aaa'), isFalse);
    // Running locally (no version) or an empty answer: never.
    expect(isNewerBuild('bbb', current: ''), isFalse);
    expect(isNewerBuild('', current: 'aaa'), isFalse);
    expect(isNewerBuild(null, current: 'aaa'), isFalse);
  });
}
