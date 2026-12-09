import 'package:flutter/material.dart';

import '../services/auth.dart';
import 'customer_screen.dart';
import 'staff_screens.dart';
import 'welcome_screen.dart';

/// Shows the right screen for whoever is signed in.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final Future<Session?> _session = Auth.current();

  @override
  Widget build(BuildContext context) => FutureBuilder<Session?>(
    future: _session,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final session = snapshot.data;
      if (session == null) return const WelcomeScreen();
      return switch (session.role) {
        Role.customer => CustomerScreen(session: session),
        Role.driver => DriverScreen(session: session),
        Role.admin => AdminScreen(session: session),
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
  await Auth.logout();
  if (context.mounted) restart(context);
}

void toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
