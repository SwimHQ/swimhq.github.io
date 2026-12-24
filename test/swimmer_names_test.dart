import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/models.dart';

Swimmer _s(String first, String last) => Swimmer(
  id: '$first $last',
  firstName: first,
  lastName: last,
  birthDate: DateTime(2010),
  gender: 'male',
);

void main() {
  test('lists show Last, First Middle', () {
    expect(_s('Ramon Miguel', 'Silang').listName, 'Silang, Ramon Miguel');
    expect(_s('Maria Luisa', 'Dela Cruz').listName, 'Dela Cruz, Maria Luisa');
    expect(listNameOf('Ana', ''), 'Ana');
  });

  test('swimmers sort A to Z by last name, then first name', () {
    final list = [
      _s('Diego', 'Vega'),
      _s('Kenji', 'Tan'),
      _s('Ramon Miguel', 'Silang'),
      _s('Andres Luis', 'Sia'),
      _s('Paolo', 'Chua'),
      _s('Anna', 'chua'),
    ]..sort(compareSwimmers);
    expect(list.map((s) => s.listName), [
      'chua, Anna',
      'Chua, Paolo',
      'Sia, Andres Luis',
      'Silang, Ramon Miguel',
      'Tan, Kenji',
      'Vega, Diego',
    ]);
  });
}
