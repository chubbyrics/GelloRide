import 'package:flutter/material.dart';

import '../core/fare.dart';
import '../core/theme.dart';
import 'auth_gate.dart';
import 'booking_screen.dart';
import 'meter_screen.dart';

const serviceIcons = {
  Service.sakay: Icons.two_wheeler,
  Service.pabili: Icons.shopping_bag_outlined,
  Service.padala: Icons.inventory_2_outlined,
};

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.name});
  final String name;

  void _open(BuildContext context, Widget screen) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: brandBackground,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  ClipOval(
                    child: Image.asset('assets/images/mascot.jpg', height: 64),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Hi, $name!',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Log out',
                    color: Colors.white,
                    onPressed: () => signOut(context),
                    icon: const Icon(Icons.logout),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                color: Colors.white,
                clipBehavior: Clip.antiAlias,
                child: Image.asset('assets/images/logo.jpg'),
              ),
              const SizedBox(height: 12),
              for (final s in Service.values)
                Card(
                  color: Colors.white,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: Brand.blue,
                      foregroundColor: Colors.white,
                      child: Icon(serviceIcons[s]),
                    ),
                    title: Text(
                      s.label,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Brand.deep,
                      ),
                    ),
                    subtitle: Text(s.subtitle),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        _open(context, BookingScreen(service: s, name: name)),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _open(context, const MeterScreen()),
                icon: const Icon(Icons.speed),
                label: const Text('Fare meter'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Paspas, safe, ug barato!',
                textAlign: TextAlign.center,
                style: TextStyle(color: Brand.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
