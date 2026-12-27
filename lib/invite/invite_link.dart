/// Invite links: a one-time invite code sent as a link, such as
/// `https://swimhq.github.io/?invite=KX7P29QD&as=parent`.
///
/// Kept free of Supabase calls so it can be tested on its own.
library;

import '../password_reset.dart';

/// The link a coach sends. [role] is 'assistant_coach', 'swimmer' or
/// 'parent' and only decides what the sign-up screen suggests.
String inviteUrl(Uri current, String code, String role) {
  final clean = cleanInviteCode(code) ?? code;
  return '${appAddress(current)}?invite=$clean&as=$role';
}

/// Takes the letters and numbers out of a code ("kx7p-29qd" ->
/// "KX7P29QD"). Returns null when it can't be a code.
String? cleanInviteCode(String? code) {
  final clean = (code ?? '').replaceAll(RegExp('[^A-Za-z0-9]'), '');
  if (clean.length != 8) return null;
  return clean.toUpperCase();
}

/// An invite someone opened, waiting to be accepted once they are
/// signed in.
class PendingInvite {
  const PendingInvite(this.code, {this.role});

  final String code;

  /// 'parent', 'swimmer' or 'assistant_coach', when the link said.
  final String? role;

  /// The invite in the address the app was opened with, if any. The
  /// details may be after `?` or after `#`.
  static PendingInvite? fromUri(Uri uri) {
    final params = <String, String>{...uri.queryParameters};
    var fragment = uri.fragment;
    final q = fragment.indexOf('?');
    if (q >= 0) fragment = fragment.substring(q + 1);
    if (fragment.startsWith('/')) fragment = fragment.substring(1);
    if (fragment.contains('=')) {
      try {
        params.addAll(Uri.splitQueryString(fragment));
      } catch (_) {
        // Not a list of settings; ignore it.
      }
    }
    final code = cleanInviteCode(params['invite']);
    if (code == null) return null;
    final role = params['as'];
    return PendingInvite(
      code,
      role: const {'parent', 'swimmer', 'assistant_coach'}.contains(role)
          ? role
          : null,
    );
  }

  /// The invite saved in the account's details at sign-up, so it
  /// survives the "confirm your email" step.
  static PendingInvite? fromMetadata(Map<String, dynamic>? data) {
    final code = cleanInviteCode(data?['invite_code'] as String?);
    if (code == null) return null;
    return PendingInvite(code, role: data?['invite_role'] as String?);
  }

  /// The account type to suggest on the sign-up screen.
  String? get accountType => switch (role) {
    'parent' => 'parent',
    'swimmer' => 'swimmer',
    'assistant_coach' => 'coach',
    _ => null,
  };

  /// The invite opened in this browser tab, until it is used.
  static PendingInvite? current;
}

/// True when this account was made by a swimmer from the login link
/// [invite] itself: they are linked without being asked. [metadata] is the
/// account's details, where sign-up saves the invite.
///
/// Everyone else is asked first. Above all, a parent who opens their
/// child's link while signed in must not become the swimmer by accident.
bool linksStraightAway(PendingInvite invite, Map<String, dynamic>? metadata) =>
    metadata?['account_type'] == 'swimmer' &&
    metadata?['invite_role'] == 'swimmer' &&
    PendingInvite.fromMetadata(metadata)?.code == invite.code;

/// Friendly words for what an invite is for, from invite_details().
String inviteDescription({
  required String clubName,
  required String role,
  String? swimmerName,
}) => switch (role) {
  'assistant_coach' => 'a coach of $clubName',
  'swimmer' => '${swimmerName ?? 'a swimmer'} at $clubName',
  _ => 'a parent of ${swimmerName ?? 'a swimmer'} at $clubName',
};

// ---------- Club join links (one link for many people) ---------------

/// The shared link for a club, like
/// `https://swimhq.github.io/?join=K7P2QD9XMR4T&for=ps`.
/// `for` says who the link is for (p = parents, s = swimmers,
/// c = coaches), so the sign-up form only offers those account types.
/// It is only a hint for the form: the server checks the link itself.
String joinUrl(
  Uri current,
  String token, {
  bool? parents,
  bool? swimmers,
  bool? coaches,
}) {
  final who = [
    if (parents == true) 'p',
    if (swimmers == true) 's',
    if (coaches == true) 'c',
  ].join();
  return '${appAddress(current)}?join=${cleanJoinToken(token) ?? token}'
      '${who.isEmpty ? '' : '&for=$who'}';
}

/// The account types ('parent', 'swimmer', 'coach') a join link's `for`
/// hint allows, in sign-up order. Null when there is no usable hint
/// (older links): then every type is offered.
List<String>? joinAccountTypes(String? forHint) {
  final f = (forHint ?? '').toLowerCase();
  final types = [
    if (f.contains('c')) 'coach',
    if (f.contains('p')) 'parent',
    if (f.contains('s')) 'swimmer',
  ];
  return types.isEmpty ? null : types;
}

/// Takes the letters and numbers out of a join code. Returns null when it
/// can't be one (join codes have 12).
String? cleanJoinToken(String? token) {
  final clean = (token ?? '').replaceAll(RegExp('[^A-Za-z0-9]'), '');
  if (clean.length != 12) return null;
  return clean.toUpperCase();
}

/// A club join link someone opened, waiting until they are signed in.
class PendingJoin {
  const PendingJoin(this.token, {this.accountTypes});

  final String token;

  /// Who the link is for, from its `for` hint ('parent', 'swimmer',
  /// 'coach'). Null for older links without one.
  final List<String>? accountTypes;

  /// The join link in the address the app was opened with, if any.
  static PendingJoin? fromUri(Uri uri) {
    final params = <String, String>{...uri.queryParameters};
    var fragment = uri.fragment;
    final q = fragment.indexOf('?');
    if (q >= 0) fragment = fragment.substring(q + 1);
    if (fragment.startsWith('/')) fragment = fragment.substring(1);
    if (fragment.contains('=')) {
      try {
        params.addAll(Uri.splitQueryString(fragment));
      } catch (_) {
        // Not a list of settings; ignore it.
      }
    }
    final token = cleanJoinToken(params['join']);
    return token == null
        ? null
        : PendingJoin(token, accountTypes: joinAccountTypes(params['for']));
  }

  /// The join link saved in the account's details at sign-up, so it
  /// survives the "confirm your email" step.
  static PendingJoin? fromMetadata(Map<String, dynamic>? data) {
    final token = cleanJoinToken(data?['join_token'] as String?);
    return token == null ? null : PendingJoin(token);
  }

  /// The join link opened in this browser tab, until it is used.
  static PendingJoin? current;
}

/// Who a join link is for, in words: "Parents and swimmers".
String joinLinkAudience({
  required bool parents,
  required bool swimmers,
  required bool coaches,
}) {
  final parts = [
    if (parents) 'parents',
    if (swimmers) 'swimmers',
    if (coaches) 'coaches',
  ];
  if (parts.isEmpty) return 'Nobody';
  final text = parts.length == 1
      ? parts.first
      : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
  return text[0].toUpperCase() + text.substring(1);
}
