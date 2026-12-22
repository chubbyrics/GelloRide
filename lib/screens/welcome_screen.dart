import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/theme.dart';
import '../services/auth.dart';
import 'auth_gate.dart';
import 'login_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  void _open(BuildContext context, Role role, {bool register = false}) =>
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => LoginScreen(role: role, startRegistering: register),
        ),
      );

  Future<void> _google(BuildContext context) async {
    try {
      await Auth.google();
      if (context.mounted) restart(context);
    } on AuthError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: brandBackground,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 8),
            Text.rich(
              const TextSpan(
                children: [
                  TextSpan(
                    text: 'Gello',
                    style: TextStyle(color: Brand.blue),
                  ),
                  TextSpan(
                    text: 'Ride',
                    style: TextStyle(color: Brand.accent),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w900),
            ),
            const Text(
              'YOUR LOCAL RIDE & DELIVERY',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Brand.deep,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 20),
            Center(
              child: Image.asset(
                'assets/images/mascot_cutout.png',
                height: 200,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Quality, affordable and reliable service for all',
              textAlign: TextAlign.center,
              style: TextStyle(color: Brand.deep, fontSize: 16),
            ),
            const SizedBox(height: 24),
            // Shown only once the Google sign-in setup is finished.
            if (googleServerClientId.isNotEmpty) ...[
              OutlinedButton.icon(
                onPressed: () => _google(context),
                icon: const Text(
                  'G',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                label: const Text('Continue with Google'),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton.icon(
              onPressed: () => _open(context, Role.customer),
              icon: const Icon(Icons.mail_outline),
              label: const Text('Log in with email'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => _open(context, Role.customer, register: true),
              child: const Text('Create a passenger account'),
            ),
            const SizedBox(height: 28),
            // Riders have their own door. Passengers never see rider forms.
            Center(
              child: TextButton(
                onPressed: () => _open(context, Role.driver),
                child: const Text(
                  'Are you a rider? Log in here',
                  style: TextStyle(color: Brand.muted),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
