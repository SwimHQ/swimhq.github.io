import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/logic.dart';

void main() {
  test('tidies meet names written in capitals', () {
    expect(
      tidyMeetName('FCAAF AGE GROUP LONG COURSE SWIM MEET 2026'),
      'FCAAF Age Group Long Course Swim Meet 2026',
    );
    expect(
      tidyMeetName('GO FULL SPEEDO LC SWIM MEET LEG3'),
      'Go Full Speedo LC Swim Meet Leg3',
    );
    expect(
      tidyMeetName('PAI ABC LC LEG 3 R1,R3 & CAR SWIM MEET'),
      'PAI ABC LC Leg 3 R1,R3 & CAR Swim Meet',
    );
    expect(
      tidyMeetName('9TH UPVST FRIENDSHIP MEET 2025'),
      '9th UPVST Friendship Meet 2025',
    );
    expect(tidyMeetName('PCA SWIM MEET 2024'), 'PCA Swim Meet 2024');
    expect(
      tidyMeetName('9th UPVST FRIENDSHIP MEET 2025'),
      '9th UPVST Friendship Meet 2025',
    );
    expect(
      tidyMeetName('FILIPINO CHINESE AAF AGE GROUP LC SWIM MEET'),
      'Filipino Chinese AAF Age Group LC Swim Meet',
    );
    expect(
      tidyMeetName('NATIONAL SPEEDO-SMART SHORT COURSE CHAMPS'),
      'National Speedo-Smart Short Course Champs',
    );
    expect(tidyMeetName('THE BEST OF THE YEAR'), 'The Best of the Year');
  });

  test('leaves mixed-case names alone', () {
    expect(tidyMeetName('10ft Swim Challenge'), '10ft Swim Challenge');
    expect(
      tidyMeetName('2025 Alabang Gators Invitational SwimmingMeet'),
      '2025 Alabang Gators Invitational SwimmingMeet',
    );
  });
}
