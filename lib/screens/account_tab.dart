import 'package:flutter/material.dart';

import '../core/booking.dart';
import '../core/theme.dart';
import '../services/auth.dart';
import 'auth_gate.dart';
import 'meter_screen.dart';
import '../services/payments.dart';
import 'payments.dart';

class AccountTab extends StatelessWidget {
  const AccountTab({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      ListTile(
        leading: const CircleAvatar(
          backgroundColor: Brand.blue,
          foregroundColor: Colors.white,
          child: Icon(Icons.person),
        ),
        title: Text(session.name),
        subtitle: Text(session.role.label),
      ),
      if (!isOnline)
        const Card(
          child: ListTile(
            leading: Icon(Icons.cloud_off, color: Brand.accent),
            title: Text('Demo mode'),
            subtitle: Text('Data is saved on this phone only.'),
          ),
        ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.speed, color: Brand.blue),
          title: const Text('Fare meter'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const MeterScreen()),
          ),
        ),
      ),
      if (session.role == Role.customer)
        for (final p in Payments.methods)
          Card(
            child: ListTile(
              leading: Icon(paymentIcons[p], color: Brand.blue),
              title: Text(p.label),
              subtitle: Text(paymentHint(p)),
            ),
          ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => signOut(context),
        icon: const Icon(Icons.logout),
        label: const Text('Log out'),
      ),
    ],
  );
}
