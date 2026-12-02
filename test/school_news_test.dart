import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/screens/school_news_screen.dart';

void main() {
  test('no clubs picked means every club', () {
    expect(targetClubs(['a', 'b'], {}), ['a', 'b']);
  });
  test('only the picked clubs, in order', () {
    expect(targetClubs(['a', 'b', 'c'], {'c', 'a'}), ['a', 'c']);
  });
}
