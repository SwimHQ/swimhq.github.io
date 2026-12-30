import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand/brand_theme.dart';

export 'brand/brand_theme.dart' show brandTheme;
import 'club_logo/club_logo.dart';
import 'config.dart';
import 'email_check.dart';
import 'invite/browser.dart';
import 'legal.dart';
import 'invite/invite_link.dart';
import 'password_reset.dart';
import 'screens/accept_terms_screen.dart';
import 'screens/home_screen.dart';
import 'screens/password_screens.dart';
import 'screens/setup_needed_screen.dart';
import 'screens/sign_in_screen.dart';
import 'season_watch.dart';
import 'settings/app_settings.dart';
import 'update/update_banner.dart';

/// The whole app. Change the name or colour here.
class SwimHQApp extends StatelessWidget {
  const SwimHQApp({super.key, this.configured});

  /// Only used by tests. Normally this comes from [AppConfig].
  final bool? configured;

  static const appName = 'SwimHQ';

  @override
  Widget build(BuildContext context) {
    final isConfigured = configured ?? AppConfig.isConfigured;
    return ValueListenableBuilder<bool>(
      valueListenable: AppSettings.darkMode,
      builder: (context, dark, home) => MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: brandTheme(),
        darkTheme: brandTheme(Brightness.dark),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        // On the website, offers a Reload when a new version is published.
        // Season totals start again with the season, even if it was left open.
        builder: (context, child) => SeasonWatch(
          child: UpdateBanner(child: child ?? const SizedBox.shrink()),
        ),
        home: home,
      ),
      child: isConfigured ? const AuthGate() : const SetupNeededScreen(),
    );
  }
}

/// Shows the sign-in screen or the home screen, depending on whether
/// someone is signed in. Switches automatically when that changes.
///
/// Also handles links from "reset your password" emails: it signs the
/// person in with the link and shows [SetNewPasswordScreen] first.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _auth = Supabase.instance.client.auth;
  late final StreamSubscription<AuthState> _sub;

  /// True while someone who opened a reset link still has to pick a
  /// new password.
  bool _settingPassword = false;

  /// True while a reset link is being checked.
  bool _checkingLink = false;

  /// A message for the sign-in screen, such as "that link expired".
  String? _linkMessage;

  @override
  void initState() {
    super.initState();
    _sub = _auth.onAuthStateChange.listen(
      (state) {
        if (!mounted) return;
        setState(() {
          if (state.event == AuthChangeEvent.passwordRecovery) {
            _settingPassword = true;
          } else if (state.event == AuthChangeEvent.signedOut) {
            _settingPassword = false;
            ClubLogos.reset();
          }
        });
      },
      onError: (Object e) {
        // For example a reset link opened in a different browser.
        if (mounted) setState(() => _linkMessage = expiredLinkMessage);
      },
    );
    _openResetLink(ResetLink.fromUri(Uri.base));
    // A "confirm your email" link.
    final confirmToken = confirmEmailToken(Uri.base);
    if (confirmToken != null) {
      clearInviteFromAddressBar();
      _openConfirmLink(confirmToken);
    }
    // An invite link: remember it until the person is signed in.
    final invite = PendingInvite.fromUri(Uri.base);
    if (invite != null) {
      PendingInvite.current = invite;
      clearInviteFromAddressBar();
    }
    // A club join link (one link for many people): the same.
    final join = PendingJoin.fromUri(Uri.base);
    if (join != null) {
      PendingJoin.current = join;
      clearInviteFromAddressBar();
    }
  }

  Future<void> _openResetLink(ResetLink link) async {
    if (link.error != null) {
      _linkMessage = link.error;
      return;
    }
    final tokenHash = link.tokenHash;
    if (tokenHash == null) return;
    setState(() => _checkingLink = true);
    try {
      await _auth.verifyOTP(type: OtpType.recovery, tokenHash: tokenHash);
      _settingPassword = true;
    } on AuthException catch (_) {
      // Already used (for example the page was refreshed) or expired.
      if (_auth.currentSession == null) _linkMessage = expiredLinkMessage;
    } catch (_) {
      _linkMessage = 'Something went wrong. Please try again.';
    }
    if (mounted) setState(() => _checkingLink = false);
  }

  /// Signs in with a "confirm your email" link, which confirms the email.
  Future<void> _openConfirmLink(String tokenHash) async {
    setState(() => _checkingLink = true);
    String? note;
    try {
      await EmailCheck.useLink(tokenHash);
      note = 'Thanks! Your email is confirmed.';
    } on AuthException catch (_) {
      // Already used (for example the page was refreshed) or expired.
      if (_auth.currentSession == null) {
        _linkMessage =
            'That link has expired or was already used. Sign in to get '
            'a new one.';
      }
    } catch (_) {
      _linkMessage = 'Something went wrong. Please try again.';
    }
    if (!mounted) return;
    setState(() => _checkingLink = false);
    if (note != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
    }
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingLink) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_auth.currentSession == null) {
      return SignInScreen(
        key: ValueKey(_linkMessage),
        initialMessage: _linkMessage,
      );
    }
    if (_settingPassword) {
      return SetNewPasswordScreen(
        onDone: () => setState(() => _settingPassword = false),
      );
    }
    // Accounts made before the current policy and terms agree to them first.
    if (needsToAcceptLegal(_auth.currentUser?.userMetadata)) {
      return AcceptTermsScreen(onAccepted: () => setState(() {}));
    }
    return const HomeScreen();
  }
}
