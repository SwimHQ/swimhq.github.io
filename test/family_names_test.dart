import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/home_screen.dart';

void main() {
  test('club rows show the person name before the role', () {
    expect(clubRowSubtitle('Parent', 'Test Acct'), 'Test Acct  ·  Parent');
    expect(clubRowSubtitle('Swimmer', ' Juan Cruz '), 'Juan Cruz  ·  Swimmer');
    expect(clubRowSubtitle('Head coach', null), 'Head coach');
    expect(clubRowSubtitle('Parent', '  '), 'Parent');
  });

  test('swimmer details line shows age, birthday and gender', () {
    final s = Swimmer(
      id: 'x',
      firstName: 'Juan',
      lastName: 'Cruz',
      birthDate: DateTime(2011, 12, 8),
      gender: 'male',
    );
    expect(
      swimmerDetailsLine(s, DateTime(2026, 12, 5)),
      'Age 14  ·  Born 8 Dec 2011  ·  Male',
    );
  });
}
