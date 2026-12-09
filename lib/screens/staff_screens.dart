import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/fare.dart';
import '../core/theme.dart';
import '../services/auth.dart';
import 'account_tab.dart';
import 'booking_list.dart';

class _StaffShell extends StatefulWidget {
  const _StaffShell({required this.title, required this.tabs});
  final String title;
  final List<(IconData, String, Widget)> tabs;

  @override
  State<_StaffShell> createState() => _StaffShellState();
}

class _StaffShellState extends State<_StaffShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: widget.tabs[_tab].$3,
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (i) => setState(() => _tab = i),
      destinations: [
        for (final t in widget.tabs)
          NavigationDestination(icon: Icon(t.$1), label: t.$2),
      ],
    ),
  );
}

class DriverScreen extends StatelessWidget {
  const DriverScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => _StaffShell(
    title: 'Driver',
    tabs: [
      (Icons.work, 'Jobs', BookingList(session: session)),
      (Icons.person, 'Account', AccountTab(session: session)),
    ],
  );
}

class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key, required this.session});
  final Session session;

  Widget _info(String title, String text) => Card(
    child: ListTile(title: Text(title), subtitle: Text(text)),
  );

  @override
  Widget build(BuildContext context) => _StaffShell(
    title: 'Admin',
    tabs: [
      (Icons.receipt_long, 'Bookings', BookingList(session: session)),
      (
        Icons.payments,
        'Rates',
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final s in Service.values)
              _info(
                '${s.label} (sample rate)',
                '₱${rates[s]!.base.toStringAsFixed(0)} first '
                    '${rates[s]!.includedKm.toStringAsFixed(0)} km, '
                    '₱${rates[s]!.perKm.toStringAsFixed(0)}/km, '
                    'service fee ₱${rates[s]!.serviceFee.toStringAsFixed(0)}',
              ),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Rates are changed in lib/core/config.dart.',
                style: TextStyle(color: Brand.muted),
              ),
            ),
          ],
        ),
      ),
      (Icons.person, 'Account', AccountTab(session: session)),
    ],
  );
}
