import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/booking.dart';
import '../core/config.dart';
import '../core/message.dart';
import '../core/theme.dart';
import '../services/auth.dart';
import '../services/bookings.dart';
import '../services/tracking.dart';
import 'auth_gate.dart';
import 'customer_screen.dart';
import 'tracking_screen.dart';

String mapPin(double lat, double lng) =>
    'https://maps.google.com/?q=${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';

String messageFor(Booking b) => bookingMessage(
  service: b.service,
  name: '${b.customerName} (${b.customerMobile})',
  pickup: b.pickup,
  pickupPin: mapPin(b.pickupLat, b.pickupLng),
  dropoff: b.dropoff,
  dropoffPin: mapPin(b.dropoffLat, b.dropoffLng),
  details: [
    b.details,
    'Payment: ${b.payment.label}',
  ].where((s) => s.isNotEmpty).join('\n'),
  km: b.km,
  fare: b.fare,
);

/// Copies the booking, then opens Messenger or the SMS app.
Future<void> sendBooking(
  BuildContext context,
  String message,
  bool messenger,
) async {
  await Clipboard.setData(ClipboardData(text: message));
  final uri = messenger
      ? (messengerPage.isEmpty ? null : Uri.https('m.me', '/$messengerPage'))
      : Uri.parse('sms:$bookingNumber?body=${Uri.encodeComponent(message)}');
  var opened = false;
  if (uri != null) {
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  if (!context.mounted) return;
  toast(
    context,
    opened
        ? 'Booking copied. Paste it if the message is empty.'
        : 'Booking copied. Paste it in your chat with GelloRide.',
  );
}

class BookingList extends StatefulWidget {
  const BookingList({super.key, required this.session});
  final Session session;

  @override
  State<BookingList> createState() => _BookingListState();
}

class _BookingListState extends State<BookingList> {
  List<Booking>? _items;
  bool _offline = false;
  Timer? _timer;
  bool _warnedLocation = false;

  @override
  void initState() {
    super.initState();
    _load();
    if (isOnline) {
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await Bookings.list(widget.session);
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _offline = result.offline;
      });
      if (!result.offline) await _syncTracking(result.items);
    } catch (_) {
      if (!mounted) return;
      setState(() => _items ??= []);
      toast(context, 'Could not load bookings.');
    }
  }

  /// Drivers share GPS while they have an accepted booking.
  Future<void> _syncTracking(List<Booking> items) async {
    if (widget.session.role != Role.driver || !isOnline) return;
    final job = items
        .where(
          (b) =>
              b.status == BookingStatus.accepted &&
              b.driverId == widget.session.id,
        )
        .firstOrNull;
    if (job == null) return DriverTracker.stop();
    final problem = await DriverTracker.start(job.id);
    if (problem != null && mounted && !_warnedLocation) {
      _warnedLocation = true;
      toast(context, 'Customers cannot see you yet. $problem');
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        toast(context, 'That did not work. Refresh and try again.');
      }
    }
    await _load();
  }

  List<Widget> _actions(Booking b) {
    final active =
        b.status == BookingStatus.pending || b.status == BookingStatus.accepted;
    if (!active) return const [];
    final cancel = TextButton(
      onPressed: () => _run(() => Bookings.cancel(b.id)),
      child: const Text('Cancel'),
    );
    return switch (widget.session.role) {
      Role.customer => [
        if (b.status == BookingStatus.accepted)
          FilledButton.tonal(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => TrackingScreen(booking: b),
              ),
            ),
            child: const Text('Track rider'),
          ),
        TextButton(
          onPressed: () => sendBooking(context, messageFor(b), true),
          child: const Text('Messenger'),
        ),
        TextButton(
          onPressed: () => sendBooking(context, messageFor(b), false),
          child: const Text('Text'),
        ),
        if (b.status == BookingStatus.pending) cancel,
      ],
      Role.driver => [
        TextButton(
          onPressed: () => launchUrl(Uri.parse('tel:${b.customerMobile}')),
          child: const Text('Call'),
        ),
        TextButton(
          onPressed: () => launchUrl(
            Uri.parse(mapPin(b.pickupLat, b.pickupLng)),
            mode: LaunchMode.externalApplication,
          ),
          child: const Text('Pickup map'),
        ),
        if (b.status == BookingStatus.pending)
          FilledButton.tonal(
            onPressed: () => _run(() => Bookings.accept(b.id, widget.session)),
            child: const Text('Accept'),
          )
        else
          FilledButton.tonal(
            onPressed: () => _run(() => Bookings.complete(b.id)),
            child: const Text('Complete'),
          ),
      ],
      Role.admin => [cancel],
    };
  }

  Widget _card(Booking b) {
    final t = b.createdAt;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(serviceIcons[b.service], color: Brand.blue),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    b.service.label,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  '₱${b.fare}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Brand.deep,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              b.status.label,
              style: const TextStyle(
                color: Brand.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text('From: ${b.pickup}'),
            Text('To: ${b.dropoff}'),
            if (b.details.isNotEmpty) Text('Details: ${b.details}'),
            if (widget.session.role == Role.driver &&
                b.status == BookingStatus.accepted &&
                isOnline)
              ValueListenableBuilder<String?>(
                valueListenable: DriverTracker.active,
                builder: (context, id, child) => Text(
                  id == b.id
                      ? 'Sharing your location with the customer'
                      : 'Location sharing is off',
                  style: TextStyle(
                    color: id == b.id ? Brand.blue : Brand.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            if (widget.session.role != Role.customer)
              Text('${b.customerName} · ${b.customerMobile}'),
            Text(
              '${b.payment.label} · ${b.km.toStringAsFixed(1)} km · '
              '${t.month}/${t.day} ${t.hour}:${t.minute.toString().padLeft(2, '0')}',
              style: const TextStyle(color: Brand.muted),
            ),
            Wrap(
              spacing: 4,
              alignment: WrapAlignment.end,
              children: _actions(b),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) return const Center(child: CircularProgressIndicator());
    final done = items
        .where((b) => b.status == BookingStatus.completed)
        .toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_offline)
            const Text(
              'You are offline. Showing saved bookings.',
              style: TextStyle(color: Brand.accent),
            ),
          if (!isOnline && widget.session.role == Role.customer)
            const Text(
              'Demo mode: send your booking by Messenger or text so it is received.',
              style: TextStyle(color: Brand.muted),
            ),
          if (widget.session.role == Role.admin)
            Card(
              child: ListTile(
                title: Text(
                  '${items.length} bookings, ${done.length} completed',
                ),
                subtitle: Text(
                  'Completed fares: ₱${done.fold(0, (sum, b) => sum + b.fare)}'
                  ' (latest 100 bookings)',
                ),
              ),
            ),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Text('No bookings yet.', textAlign: TextAlign.center),
            ),
          for (final b in items) _card(b),
        ],
      ),
    );
  }
}
