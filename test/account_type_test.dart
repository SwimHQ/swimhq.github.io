import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/account_type.dart';

void main() {
  bool show(
    String? type, {
    bool coach = false,
    bool admin = false,
    bool inClub = false,
  }) => showRegisterClub(
    accountType: type,
    isCoachSomewhere: coach,
    isSchoolAdmin: admin,
    inAnyClub: inClub,
  );

  test('parents and swimmers never see Register a club or school', () {
    expect(show('parent'), isFalse);
    expect(show('swimmer'), isFalse);
    expect(show('parent', inClub: true), isFalse);
  });

  test('new coaches see it', () {
    expect(show('coach'), isTrue);
  });

  test('older accounts with no type keep the old rule', () {
    expect(show(null), isTrue);
    expect(show(null, inClub: true), isFalse);
  });

  test('real coaches and school admins always see it', () {
    expect(show('parent', coach: true, inClub: true), isTrue);
    expect(show('swimmer', admin: true), isTrue);
  });
}
