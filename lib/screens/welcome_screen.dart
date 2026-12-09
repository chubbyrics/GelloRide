import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/auth.dart';
import 'auth_gate.dart';
import 'login_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  void _open(BuildContext context, Role role) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => LoginScreen(role: role)),
  );

  Future<void> _google(BuildContext context) async {
    try {
      await Auth.google();
    } on AuthError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Image.asset('assets/images/logo.jpg'),
          const SizedBox(height: 16),
          Center(
            child: ClipOval(
              child: Image.asset('assets/images/mascot.jpg', height: 200),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Sakay, pabili ug padala',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Brand.deep,
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () => _google(context),
            icon: const Text(
              'G',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            label: const Text('Continue with Google'),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _open(context, Role.customer),
            icon: const Icon(Icons.mail_outline),
            label: const Text('Continue with email'),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: () => _open(context, Role.driver),
                child: const Text('Driver login'),
              ),
              TextButton(
                onPressed: () => _open(context, Role.admin),
                child: const Text('Admin login'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
