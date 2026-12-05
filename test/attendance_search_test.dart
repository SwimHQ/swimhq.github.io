import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/models.dart';

void main() {
  bool m(String s) => nameMatchesSearch(s, 'Marielle Anne T', 'Lopez');

  test('empty search shows everyone', () {
    expect(m(''), isTrue);
    expect(m('   '), isTrue);
  });

  test('matches first, middle or last name, any capitals', () {
    expect(m('lopez'), isTrue);
    expect(m('MARI'), isTrue);
    expect(m('anne'), isTrue);
  });

  test('every word must match, commas ignored', () {
    expect(m('lopez mar'), isTrue);
    expect(m('Lopez, Marielle'), isTrue);
    expect(m('lopez dior'), isFalse);
    expect(m('ang'), isFalse);
  });
}
