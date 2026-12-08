import 'package:flutter/material.dart';

import '../core/fare.dart';
import '../core/theme.dart';
import 'booking_screen.dart';
import 'meter_screen.dart';

const serviceIcons = {
  Service.sakay: Icons.two_wheeler,
  Service.pabili: Icons.shopping_bag_outlined,
  Service.padala: Icons.inventory_2_outlined,
};

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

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
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset('assets/images/logo.jpg'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Kasaligan sa sakay ug hatod!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Brand.navy,
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: ClipOval(
                  child: Image.asset('assets/images/mascot.jpg', height: 180),
                ),
              ),
              const SizedBox(height: 16),
              for (final s in Service.values)
                Card(
                  color: Colors.white,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: Brand.peach,
                      foregroundColor: Brand.terracotta,
                      child: Icon(serviceIcons[s]),
                    ),
                    title: Text(
                      s.label,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Brand.navy,
                      ),
                    ),
                    subtitle: Text(s.subtitle),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(context, BookingScreen(service: s)),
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
                style: TextStyle(color: Brand.slate),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
