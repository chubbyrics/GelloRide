import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/api.dart';
import '../services/auth.dart';
import '../services/driver_status.dart';
import 'account_tab.dart';
import 'auth_gate.dart';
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
      (
        Icons.work,
        'Jobs',
        Column(
          children: [
            _OnlineSwitch(session: session),
            Expanded(child: BookingList(session: session)),
          ],
        ),
      ),
      (Icons.person, 'Account', AccountTab(session: session)),
    ],
  );
}

/// Admins use the website, not the phone app.
class AdminOnWebScreen extends StatelessWidget {
  const AdminOnWebScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: brandBackground,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.desktop_windows, size: 56, color: Brand.blue),
                const SizedBox(height: 16),
                const Text(
                  'Admin is on the website',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: Brand.deep,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Open the GelloRide admin page in a browser on your laptop or phone.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Brand.muted),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => signOut(context),
                  child: const Text('Log out'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _OnlineSwitch extends StatelessWidget {
  const _OnlineSwitch({required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: DriverStatus.approval,
    builder: (context, approval, child) {
      if (approval != 'approved') {
        return ListTile(
          tileColor: Brand.peach,
          leading: const Icon(Icons.hourglass_top),
          title: Text(
            approval == 'suspended'
                ? 'Your account is suspended'
                : 'Waiting for approval',
          ),
          subtitle: const Text(
            'An admin must approve your driver account before you can take bookings.',
          ),
        );
      }
      return ValueListenableBuilder<bool>(
        valueListenable: DriverStatus.online,
        builder: (context, online, child) => SwitchListTile(
          tileColor: online ? Brand.ice : null,
          title: Text(online ? 'You are online' : 'You are offline'),
          subtitle: Text(
            online
                ? 'New bookings will appear here.'
                : 'Go online to see and accept bookings.',
          ),
          value: online,
          onChanged: (v) async {
            try {
              await DriverStatus.set(session, v);
            } on ApiError catch (e) {
              if (context.mounted) toast(context, e.message);
            } catch (_) {
              if (context.mounted) toast(context, 'Could not change status.');
            }
          },
        ),
      );
    },
  );
}
