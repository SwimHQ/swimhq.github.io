import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../invite/browser.dart';
import '../invite/invite_link.dart';
import '../password_reset.dart';
import '../widgets/common.dart';

/// Makes a one-time invite (a link plus its code) and shows it, ready to
/// share or copy.
/// [role] is 'assistant_coach', 'swimmer' or 'parent'; swimmer and parent
/// codes need [swimmerId]. Returns true if a code was made.
Future<bool> createAndShowInvite(
  BuildContext context, {
  required String clubId,
  required String role,
  String? swimmerId,
  required String forWhom,
}) async {
  String? code;
  final ok = await runAction(context, () async {
    code = await db.rpc(
      'create_invite_code',
      params: {'p_club_id': clubId, 'p_role': role, 'p_swimmer_id': swimmerId},
    ) as String;
  });
  if (!ok || code == null || !context.mounted) return false;
  await showInviteCode(context, code: code!, role: role, forWhom: forWhom);
  return true;
}

/// The message a coach sends: the invite link first, the code as a
/// fallback.
String inviteMessage({
  required Uri appUri,
  required String code,
  required String role,
  required String forWhom,
}) {
  final joinsAs = switch (role) {
    'assistant_coach' => 'as a coach',
    'swimmer' => 'as $forWhom',
    _ => 'as a parent of $forWhom',
  };
  return 'Join our swim club on SwimHQ $joinsAs.\n'
      'Tap this link to create your account (or sign in):\n'
      '${inviteUrl(appUri, code, role)}\n'
      'Link not working? Open ${appAddress(appUri)}, tap '
      '"Enter an invite code" and type: $code\n'
      'It works once and expires in 7 days.';
}

/// Shows an invite with a message the coach can share or copy.
Future<void> showInviteCode(
  BuildContext context, {
  required String code,
  required String role,
  required String forWhom,
}) {
  final message = inviteMessage(
    appUri: linkBase(),
    code: code,
    role: role,
    forWhom: forWhom,
  );
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(switch (role) {
        'assistant_coach' => 'Coach invite link',
        'swimmer' => 'Login link for $forWhom',
        _ => 'Parent link for $forWhom',
      }),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: SelectableText(
              code,
              style: Theme.of(context).textTheme.displaySmall
                  ?.copyWith(letterSpacing: 4),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Send this by Messenger, Viber, text or email:'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(message),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: message));
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('Message copied.')));
            }
          },
          child: const Text('Copy message'),
        ),
        FilledButton.icon(
          onPressed: () async {
            if (await shareText(message)) return;
            // No share sheet (most computers): copy instead.
            await Clipboard.setData(ClipboardData(text: message));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Message copied. Paste it in a chat.'),
                ),
              );
            }
          },
          icon: const Icon(Icons.share),
          label: const Text('Share'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
