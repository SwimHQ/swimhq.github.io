import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';

void main() {
  test('splits "Name (Club)"', () {
    expect(splitClubName('Bianca Cruz (Xavier School Swim Club)'), (
      'Bianca Cruz',
      'Xavier School Swim Club',
    ));
    expect(splitClubName('Ana (Bea) Cruz (BL Makati)'), (
      'Ana (Bea) Cruz',
      'BL Makati',
    ));
    expect(splitClubName('Ana Cruz'), ('Ana Cruz', ''));
  });
}
