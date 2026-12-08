import 'package:flutter/material.dart';

import '../services/auth.dart';
import 'home_screen.dart';
import 'staff_screens.dart';
import 'welcome_screen.dart';

/// Shows the right screen for whoever is signed in.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder<Session?>(
    future: Auth.current(),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final session = snapshot.data;
      return switch (session?.role) {
        null => const WelcomeScreen(),
        Role.customer => HomeScreen(name: session!.name),
        Role.driver => DriverScreen(name: session!.name),
        Role.admin => AdminScreen(name: session!.name),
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
