import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/fare.dart';
import '../core/theme.dart';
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

class _OnlineSwitch extends StatelessWidget {
  const _OnlineSwitch({required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: DriverStatus.online,
    builder: (context, online, child) => SwitchListTile(
      tileColor: online ? Brand.ice : null,
      title: Text(online ? 'You are online' : 'You are offline'),
      subtitle: Text(
        online
            ? 'New bookings will appear and alert you.'
            : 'Go online to see and accept bookings.',
      ),
      value: online,
      onChanged: (v) async {
        try {
          await DriverStatus.set(session, v);
        } catch (_) {
          if (context.mounted) toast(context, 'Could not change status.');
        }
      },
    ),
  );
}

/// Admin: see drivers and give or remove the driver role by email.
class _StaffTab extends StatefulWidget {
  const _StaffTab();

  @override
  State<_StaffTab> createState() => _StaffTabState();
}

class _StaffTabState extends State<_StaffTab> {
  final _email = TextEditingController();
  List<Map<String, dynamic>>? _drivers;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!isOnline) return setState(() => _drivers = []);
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'driver')
          .get();
      if (mounted)
        setState(() => _drivers = [for (final d in snap.docs) d.data()]);
    } catch (_) {
      if (mounted) {
        setState(() => _drivers = []);
        toast(context, 'Could not load drivers.');
      }
    }
  }

  Future<void> _set(String role) async {
    if (_email.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final res = await FirebaseFunctions.instanceFor(region: functionsRegion)
          .httpsCallable('setUserRole')
          .call<Object?>({'email': _email.text.trim(), 'role': role});
      final name = (res.data as Map)['name'];
      if (mounted) {
        toast(
          context,
          role == 'driver'
              ? '$name is now a driver.'
              : '$name is a customer again.',
        );
        _email.clear();
      }
    } on FirebaseFunctionsException catch (e) {
      if (mounted) toast(context, e.message ?? 'That did not work.');
    } catch (_) {
      if (mounted) toast(context, 'Could not reach the server.');
    }
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!isOnline) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('Managing drivers needs the online database.'),
        ),
      );
    }
    final drivers = _drivers;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'The person must sign up in the app first. Then enter their email.',
          style: TextStyle(color: Brand.muted),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Their email'),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy ? null : () => _set('driver'),
          child: const Text('Make driver'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy ? null : () => _set('customer'),
          child: const Text('Remove driver'),
        ),
        const SizedBox(height: 16),
        if (drivers == null) const Center(child: CircularProgressIndicator()),
        if (drivers != null && drivers.isEmpty) const Text('No drivers yet.'),
        for (final d in drivers ?? const <Map<String, dynamic>>[])
          Card(
            child: ListTile(
              leading: Icon(
                Icons.two_wheeler,
                color: d['online'] == true ? Brand.blue : Brand.muted,
              ),
              title: Text(
                '${d['full_name'] ?? ''}'.isEmpty
                    ? 'Driver'
                    : '${d['full_name']}',
              ),
              subtitle: Text(d['online'] == true ? 'Online' : 'Offline'),
            ),
          ),
      ],
    );
  }
}
