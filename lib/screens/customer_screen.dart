import 'package:flutter/material.dart';

import '../core/fare.dart';
import '../core/theme.dart';
import '../services/auth.dart';
import '../services/bookings.dart';
import 'account_tab.dart';
import 'booking_list.dart';
import 'booking_screen.dart';
import 'tracking_screen.dart';

const serviceIcons = {
  Service.sakay: Icons.two_wheeler,
  Service.pabili: Icons.shopping_bag,
  Service.padala: Icons.inventory_2,
};

class CustomerScreen extends StatefulWidget {
  const CustomerScreen({super.key, required this.session});
  final Session session;

  @override
  State<CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends State<CustomerScreen> {
  int _tab = 0;

  Future<void> _book(Service service) async {
    final bookedId = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            BookingScreen(service: service, session: widget.session),
      ),
    );
    if (bookedId == null || !mounted) return;
    setState(() => _tab = 1);
    if (isOnline) {
      // Straight to the live trip screen: finding a rider, then the rider on the map.
      try {
        final booking = await Bookings.get(bookedId);
        if (!mounted) return;
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => TrackingScreen(booking: booking)),
        );
      } catch (_) {}
    }
  }

  Widget _tile(Service s) => Expanded(
    child: Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _book(s),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: Brand.ice,
                child: Icon(serviceIcons[s], color: Brand.blue, size: 28),
              ),
              const SizedBox(height: 8),
              Text(
                s.label,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Brand.deep,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _home() => SafeArea(
    child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Hi, ${widget.session.name}',
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: Brand.deep,
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.search, color: Brand.blue),
            title: const Text(
              'Where to?',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            trailing: const Icon(Icons.arrow_forward),
            onTap: () => _book(Service.sakay),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [for (final s in Service.values) _tile(s)]),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Brand.deep, Brand.blue, Brand.sky],
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Paspas, safe, ug barato!\nSee your fare before you book.',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ClipOval(
                child: Image.asset('assets/images/mascot.jpg', height: 76),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: switch (_tab) {
      0 => _home(),
      1 => SafeArea(child: BookingList(session: widget.session)),
      _ => SafeArea(child: AccountTab(session: widget.session)),
    },
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (i) => setState(() => _tab = i),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
        NavigationDestination(
          icon: Icon(Icons.receipt_long),
          label: 'Activity',
        ),
        NavigationDestination(icon: Icon(Icons.person), label: 'Account'),
      ],
    ),
  );
}
