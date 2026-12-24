import 'package:flutter_test/flutter_test.dart';
import 'package:swimbase/invite/invite_link.dart';
import 'package:swimbase/invite/join_poster.dart';
import 'package:swimbase/screens/join_links_screen.dart';
import 'package:swimbase/screens/link_requests.dart';

void main() {
  group('join links', () {
    test('reads ?join= from the address', () {
      final j = PendingJoin.fromUri(
        Uri.parse('https://swimhq.github.io/?join=k7p2qd9xmr4t'),
      );
      expect(j?.token, 'K7P2QD9XMR4T');
    });

    test('reads join after # too', () {
      final j = PendingJoin.fromUri(
        Uri.parse('https://swimhq.github.io/#/?join=K7P2-QD9X-MR4T'),
      );
      expect(j?.token, 'K7P2QD9XMR4T');
    });

    test('ignores wrong lengths and invite links', () {
      expect(
        PendingJoin.fromUri(Uri.parse('https://swimhq.github.io/?join=ABC')),
        isNull,
      );
      expect(
        PendingJoin.fromUri(
          Uri.parse('https://swimhq.github.io/?invite=KX7P29QD'),
        ),
        isNull,
      );
    });

    test('kept in sign-up details', () {
      expect(
        PendingJoin.fromMetadata({'join_token': 'K7P2QD9XMR4T'})?.token,
        'K7P2QD9XMR4T',
      );
      expect(PendingJoin.fromMetadata({'join_token': null}), isNull);
      expect(PendingJoin.fromMetadata(null), isNull);
    });

    test('link address', () {
      expect(
        joinUrl(Uri.parse('https://swimhq.github.io/#/home'), 'k7p2qd9xmr4t'),
        'https://swimhq.github.io/?join=K7P2QD9XMR4T',
      );
      expect(
        joinUrl(
          Uri.parse('https://swimhq.github.io/'),
          'K7P2QD9XMR4T',
          parents: true,
          swimmers: true,
          coaches: false,
        ),
        'https://swimhq.github.io/?join=K7P2QD9XMR4T&for=ps',
      );
    });

    test('a family link does not offer Coach at sign-up', () {
      final family = PendingJoin.fromUri(
        Uri.parse('https://swimhq.github.io/?join=K7P2QD9XMR4T&for=ps'),
      );
      expect(family?.accountTypes, ['parent', 'swimmer']);
      final staff = PendingJoin.fromUri(
        Uri.parse('https://swimhq.github.io/?join=K7P2QD9XMR4T&for=c'),
      );
      expect(staff?.accountTypes, ['coach']);
      final old = PendingJoin.fromUri(
        Uri.parse('https://swimhq.github.io/?join=K7P2QD9XMR4T'),
      );
      expect(old?.accountTypes, isNull);
    });

    test('wrong-birthday requests are marked for the head coach', () {
      expect(
        coachRequestNote({'role': 'parent', 'birthday_unverified': true}),
        contains("Birthday didn't match"),
      );
      expect(
        coachRequestNote({'role': 'parent', 'birthday_unverified': false}),
        'Birthday matched',
      );
    });

    test('linked right away, or a coach checks a different last name', () {
      final (done, ok) = linkRequestOutcome({'status': 'linked'}, 'Juan Cruz');
      expect(ok, isTrue);
      expect(done, contains('linked to Juan Cruz'));
      final (wait, sent) = linkRequestOutcome(
        {'status': 'sent', 'reason': 'last_name'},
        'Juan Cruz',
        fromJoinLink: true,
      );
      expect(sent, isTrue);
      expect(wait, contains('last name is different'));
    });

    test('an unconfirmed email or a new swimmer waits for a coach', () {
      final (email, sent) = linkRequestOutcome(
        {'status': 'sent', 'reason': 'email'},
        'Juan Cruz',
        fromJoinLink: true,
      );
      expect(sent, isTrue);
      expect(email, contains("haven't confirmed your email"));
      final (added, _) = linkRequestOutcome(
        {'status': 'sent'},
        'Juan Cruz',
        fromJoinLink: true,
      );
      expect(added, startsWith('Request sent.'));
    });

    test('who a link is for, in words', () {
      expect(
        joinLinkAudience(parents: true, swimmers: true, coaches: false),
        'Parents and swimmers',
      );
      expect(
        joinLinkAudience(parents: true, swimmers: true, coaches: true),
        'Parents, swimmers and coaches',
      );
      expect(
        joinLinkAudience(parents: false, swimmers: false, coaches: true),
        'Coaches',
      );
    });

    test('share message', () {
      expect(
        joinShareMessage(clubName: 'Marlins', url: 'U', coachesOnly: false),
        contains('pick your swimmer'),
      );
      expect(
        joinShareMessage(clubName: 'Marlins', url: 'U', coachesOnly: true),
        contains('as a coach'),
      );
    });
  });

  group('QR poster', () {
    test('QR is a square SVG with dark squares', () {
      final svg = qrSvg('https://swimhq.github.io/?join=K7P2QD9XMR4T');
      expect(svg, startsWith('<svg'));
      expect(svg, contains('h1v1h-1z'));
    });

    test('poster escapes the club name and shows the link', () {
      final html = joinPosterHtml(
        clubName: 'A&B <Swim>',
        url: 'https://swimhq.github.io/?join=K7P2QD9XMR4T',
        audience: 'Parents and swimmers',
      );
      expect(html, contains('Join A&amp;B &lt;Swim&gt;'));
      expect(html, isNot(contains('<Swim>')));
      expect(html, contains('?join=K7P2QD9XMR4T'));
    });
  });

  group('coach approval words', () {
    test('coach requests', () {
      expect(linkRequestLabel('assistant_coach', ''), 'Coach');
      expect(
        coachRequestNote({'role': 'assistant_coach'}),
        'Asked with a coach join link',
      );
      expect(
        coachApproveMessage(
          role: 'assistant_coach',
          asker: 'Bea',
          swimmer: '',
          isNew: false,
        ),
        contains('assistant coach'),
      );
    });

    test('new swimmer requests', () {
      expect(
        coachRequestNote({
          'role': 'parent',
          'is_new': true,
          'new_birth_date': '2014-01-02',
          'new_gender': 'male',
        }),
        'New swimmer, not on your list yet  ·  born 2 Jan 2014  ·  Male',
      );
      expect(
        coachApproveMessage(
          role: 'parent',
          asker: 'Bea',
          swimmer: 'Ben Cruz',
          isNew: true,
        ),
        startsWith('Ben Cruz will be added to the club'),
      );
      expect(coachRequestNote({'role': 'parent'}), 'Birthday matched');
    });
  });
}
