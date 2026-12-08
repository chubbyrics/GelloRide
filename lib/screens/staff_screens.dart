import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/fare.dart';
import '../core/theme.dart';
import 'auth_gate.dart';
import 'meter_screen.dart';

AppBar _bar(BuildContext context, String title) => AppBar(
  title: Text(title),
  actions: [
    IconButton(
      tooltip: 'Log out',
      onPressed: () => signOut(context),
      icon: const Icon(Icons.logout),
    ),
  ],
);

Widget _info(IconData icon, String title, String text) => Card(
  color: Colors.white,
  child: ListTile(
    leading: Icon(icon, color: Brand.blue),
    title: Text(title),
    subtitle: Text(text),
  ),
);

List<Widget> _rateCards() => [
  for (final s in Service.values)
    _info(
      Icons.payments_outlined,
      '${s.label} rate (sample)',
      '₱${rates[s]!.base.toStringAsFixed(0)} first '
          '${rates[s]!.includedKm.toStringAsFixed(0)} km, '
          '₱${rates[s]!.perKm.toStringAsFixed(0)}/km, '
          '₱${rates[s]!.perWaitMin.toStringAsFixed(0)}/min waiting, '
          'service fee ₱${rates[s]!.serviceFee.toStringAsFixed(0)}',
    ),
];

class DriverScreen extends StatelessWidget {
  const DriverScreen({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _bar(context, 'Driver: $name'),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const MeterScreen()),
          ),
          icon: const Icon(Icons.speed),
          label: const Text('Start fare meter'),
        ),
        const SizedBox(height: 12),
        _info(
          Icons.notifications_none,
          'Incoming bookings',
          'Not connected yet. Bookings arrive by Messenger or text.',
        ),
        ..._rateCards(),
      ],
    ),
  );
}

class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _bar(context, 'Admin: $name'),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _info(
          Icons.chat_bubble_outline,
          'Messenger page',
          messengerPage.isEmpty ? 'Not set' : messengerPage,
        ),
        _info(
          Icons.phone_outlined,
          'Booking number',
          bookingNumber.isEmpty ? 'Not set' : bookingNumber,
        ),
        ..._rateCards(),
        _info(
          Icons.cloud_off,
          'Drivers, customers and bookings',
          'Managing these needs an online server, which is not set up yet.',
        ),
      ],
    ),
  );
}
