import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/fare.dart';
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
      (Icons.badge, 'Drivers', const _StaffTab()),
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

/// Admin: approve or suspend drivers.
class _StaffTab extends StatefulWidget {
  const _StaffTab();

  @override
  State<_StaffTab> createState() => _StaffTabState();
}

class _StaffTabState extends State<_StaffTab> {
  List<Map<String, dynamic>>? _drivers;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!isOnline) return setState(() => _drivers = []);
    try {
      final list = await Api.call('GET', '/admin/drivers') as List;
      if (mounted) {
        setState(
          () => _drivers = [
            for (final d in list) Map<String, dynamic>.from(d as Map),
          ],
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _drivers = []);
        toast(context, 'Could not load drivers.');
      }
    }
  }

  Future<void> _change(String id, String action) async {
    setState(() => _busyId = id);
    try {
      await Api.call('POST', '/admin/drivers/$id/$action');
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, 'Could not reach the server.');
    }
    if (mounted) setState(() => _busyId = null);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!isOnline) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('Managing drivers needs the server to be connected.'),
        ),
      );
    }
    final drivers = _drivers;
    if (drivers == null)
      return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Drivers sign up in the app, then wait here for your approval.',
            style: TextStyle(color: Brand.muted),
          ),
          const SizedBox(height: 8),
          if (drivers.isEmpty) const Text('No drivers yet.'),
          for (final d in drivers)
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.two_wheeler,
                  color: d['online'] == true ? Brand.blue : Brand.muted,
                ),
                title: Text('${d['full_name'] ?? 'Driver'}'),
                subtitle: Text(
                  [
                    '${d['email'] ?? ''}',
                    if ('${d['phone'] ?? ''}'.isNotEmpty) '${d['phone']}',
                    if ('${d['plate'] ?? ''}'.isNotEmpty) '${d['plate']}',
                    switch (d['status']) {
                      'approved' => d['online'] == true ? 'Online' : 'Offline',
                      'suspended' => 'Suspended',
                      _ => 'Waiting for approval',
                    },
                  ].join(' • '),
                ),
                trailing: _busyId == d['id']
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : d['status'] == 'approved'
                    ? TextButton(
                        onPressed: () => _change('${d['id']}', 'suspend'),
                        child: const Text('Suspend'),
                      )
                    : FilledButton(
                        onPressed: () => _change('${d['id']}', 'approve'),
                        child: const Text('Approve'),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}
