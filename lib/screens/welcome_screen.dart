import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/auth.dart';
import 'login_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  void _open(BuildContext context, Role role) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => LoginScreen(role: role)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: brandBackground,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Card(
              color: Colors.white,
              clipBehavior: Clip.antiAlias,
              child: Image.asset('assets/images/logo.jpg'),
            ),
            const SizedBox(height: 20),
            Center(
              child: ClipOval(
                child: Image.asset('assets/images/mascot.jpg', height: 200),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => _open(context, Role.customer),
              icon: const Icon(Icons.person),
              label: const Text('Passenger / Customer'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _open(context, Role.driver),
              icon: const Icon(Icons.two_wheeler),
              label: const Text('Driver login'),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () => _open(context, Role.admin),
              icon: const Icon(Icons.admin_panel_settings_outlined),
              label: const Text('Admin login'),
            ),
          ],
        ),
      ),
    ),
  );
}
