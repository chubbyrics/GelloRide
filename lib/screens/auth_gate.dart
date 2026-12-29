import 'package:flutter/material.dart';

import '../core/config.dart';
import '../services/alerts.dart';
import '../services/app_lock.dart';
import '../services/auth.dart';
import '../services/tracking.dart';
import 'customer_screen.dart';
import 'intro_screen.dart';
import 'lock_gate.dart';
import 'profile_setup_screen.dart';
import 'splash_screen.dart';
import 'staff_screens.dart';
import 'welcome_screen.dart';

/// Shows the right screen for whoever is signed in.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, this.minSplash = Duration.zero});

  /// Shows the opening page for at least this long.
  final Duration minSplash;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final Future<Session?> _session = _load();
  bool _showIntro = false;
  static bool _introShownThisLaunch = false;

  Future<Session?> _load() async {
    final results = await Future.wait<Object?>([
      Auth.current(),
      introSeen(),
      Future<void>.delayed(widget.minSplash),
    ]);
    final session = results[0] as Session?;
    final unseen =
        results[1] == false || (introEveryLaunch && !_introShownThisLaunch);
    _showIntro = session == null && unseen;
    if (_showIntro) _introShownThisLaunch = true;
    if (session != null) await AppLock.start(session.id);
    return session;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Session?>(
    future: _session,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const SplashScreen();
      }
      final session = snapshot.data;
      if (session == null) {
        return _showIntro
            ? IntroScreen(onDone: () => setState(() => _showIntro = false))
            : const WelcomeScreen();
      }
      if (isOnline && session.role != Role.admin && session.needs.isNotEmpty) {
        return ProfileSetupScreen(session: session);
      }
      return switch (session.role) {
        Role.customer => AlertWatcher(
          session: session,
          child: FingerprintOffer(
            userId: session.id,
            child: CustomerScreen(session: session),
          ),
        ),
        Role.driver => AlertWatcher(
          session: session,
          child: FingerprintOffer(
            userId: session.id,
            child: DriverScreen(session: session),
          ),
        ),
        Role.admin => const AdminOnWebScreen(),
      };
    },
  );
}

/// Rebuilds from the start after signing in or out.
void restart(BuildContext context) => Navigator.pushAndRemoveUntil(
  context,
  MaterialPageRoute<void>(builder: (_) => const AuthGate()),
  (_) => false,
);

Future<void> signOut(BuildContext context) async {
  await DriverTracker.stop();
  await Auth.logout();
  if (context.mounted) restart(context);
}

void toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
