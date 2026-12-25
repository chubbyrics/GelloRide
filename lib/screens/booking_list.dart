import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/booking.dart';
import '../core/config.dart';
import '../core/message.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/auth.dart';
import '../services/bookings.dart';
import '../widgets/cancel_reason.dart';
import '../services/driver_status.dart';
import '../services/payments.dart';
import '../services/tracking.dart';
import '../widgets/person_photo.dart';
import 'auth_gate.dart';
import 'chat_screen.dart';
import 'customer_screen.dart';
import 'rate_dialog.dart';
import 'safety_sheets.dart';
import 'driver_trip_screen.dart';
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
    _start();
    if (isOnline) {
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
    }
  }

  bool get _isDriver => widget.session.role == Role.driver;

  Future<void> _start() async {
    if (_isDriver) {
      await DriverStatus.load(widget.session);
      // Reload when the driver goes online or offline.
      DriverStatus.online.addListener(_load);
    }
    await _load();
  }

  @override
  void dispose() {
    if (_isDriver) DriverStatus.online.removeListener(_load);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await Bookings.list(
        widget.session,
        driverOnline: DriverStatus.online.value,
      );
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
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) {
        toast(context, 'That did not work. Refresh and try again.');
      }
    }
    await _load();
  }

  Future<void> _payNow(Booking b) async {
    final problem = await Payments.pay(b.id, b.payment);
    if (problem != null && mounted) toast(context, problem);
  }

  Future<void> _rate(Booking b) async {
    final r = await askRating(context);
    if (r != null) await _run(() => Bookings.rate(b.id, r.stars, r.comment));
  }

  /// Last chat message each booking showed us, for the "new message" mark.
  final _seenMsg = <String, int>{};

  bool _unread(Booking b) =>
      (b.lastMsgId ?? 0) > (_seenMsg[b.id] ?? 0) &&
      b.lastMsgSender != widget.session.id;

  Future<void> _chat(Booking b) async {
    setState(() => _seenMsg[b.id] = b.lastMsgId ?? 0);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          bookingId: b.id,
          otherName: b.customerName,
          asDriver: true,
        ),
      ),
    );
    await _load();
  }

  void _openTrip(Booking b) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => TrackingScreen(booking: b)),
  ).then((_) => _load());

  void _openDriverTrip(Booking b) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => DriverTripScreen(booking: b)),
  ).then((_) => _load());

  String _payLabel(Booking b) {
    if (b.payment == Payment.cash) return 'Cash';
    if (b.isPaid) return 'Paid via ${b.payment.label}';
    if (b.paymentStatus == 'review')
      return '${b.payment.label} (payment needs review)';
    return Payments.usesPayMongo
        ? '${b.payment.label} (not paid yet)'
        : b.payment.label;
  }

  List<Widget> _actions(Booking b) {
    if (widget.session.role == Role.customer &&
        b.status == BookingStatus.completed &&
        b.rating == null) {
      return [
        FilledButton.tonal(
          onPressed: () => _rate(b),
          child: const Text('Rate rider'),
        ),
        TextButton(
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => ReceiptScreen(booking: b)),
          ),
          child: const Text('Receipt'),
        ),
      ];
    }
    final active =
        b.status == BookingStatus.pending || b.status == BookingStatus.accepted;
    if (!active) {
      if (widget.session.role == Role.admin) return const [];
      return [
        TextButton(
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => ReceiptScreen(booking: b)),
          ),
          child: const Text('Receipt'),
        ),
        if (isOnline)
          TextButton(
            onPressed: () => showReportDialog(context, b),
            child: const Text('Report a problem'),
          ),
      ];
    }
    final cancel = TextButton(
      onPressed: () async {
        if (widget.session.role == Role.admin) {
          await _run(() => Bookings.cancel(b.id, reason: 'Cancelled by admin'));
          return;
        }
        final reason = await askCancelReason(
          context,
          rider: false,
          title: 'Cancel this booking?',
        );
        if (reason != null)
          await _run(() => Bookings.cancel(b.id, reason: reason));
      },
      child: const Text('Cancel'),
    );
    return switch (widget.session.role) {
      Role.customer => [
        if (Payments.isOnlineMethod(b.payment) && b.paymentStatus == 'unpaid')
          FilledButton(
            onPressed: () => _payNow(b),
            child: Text('Pay now · ₱${b.fare}'),
          ),
        FilledButton.tonal(
          onPressed: () => _openTrip(b),
          child: Text(
            b.status == BookingStatus.accepted ? 'Track rider' : 'Open trip',
          ),
        ),
        if (!isOnline) ...[
          TextButton(
            onPressed: () => sendBooking(context, messageFor(b), true),
            child: const Text('Messenger'),
          ),
          TextButton(
            onPressed: () => sendBooking(context, messageFor(b), false),
            child: const Text('Text'),
          ),
        ],
        if (b.status == BookingStatus.pending) cancel,
      ],
      Role.driver => [
        if (isOnline && b.status == BookingStatus.accepted)
          TextButton(
            onPressed: () => _chat(b),
            child: Text(_unread(b) ? 'Chat ●' : 'Chat'),
          ),
        if (b.customerMobile.isNotEmpty)
          TextButton(
            onPressed: () => launchUrl(Uri.parse('tel:${b.customerMobile}')),
            child: const Text('Call'),
          ),
        if (isOnline && b.status == BookingStatus.accepted)
          FilledButton.icon(
            onPressed: () => _openDriverTrip(b),
            icon: const Icon(Icons.navigation),
            label: const Text('Navigate'),
          )
        else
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
        else if (isOnline && b.rawStatus == 'accepted')
          FilledButton.tonal(
            onPressed: () => _run(() => Bookings.step(b.id, 'arrived')),
            child: const Text('I have arrived'),
          )
        else if (isOnline && b.rawStatus == 'arrived')
          FilledButton.tonal(
            onPressed: () => _run(() => Bookings.step(b.id, 'ongoing')),
            child: const Text('Start trip'),
          )
        else
          FilledButton.tonal(
            onPressed: () => _run(() => Bookings.complete(b.id)),
            child: const Text('Complete'),
          ),
        if (isOnline && (b.rawStatus == 'accepted' || b.rawStatus == 'arrived'))
          TextButton(
            onPressed: () async {
              final reason = await askCancelReason(
                context,
                rider: true,
                title: 'Give up this job?',
                message: 'The job goes back to other riders.',
                confirm: 'Give up job',
              );
              if (reason != null) {
                await _run(() => Bookings.cancel(b.id, reason: reason));
              }
            },
            child: const Text('Give up job'),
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
              b.statusLabel,
              style: const TextStyle(
                color: Brand.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text('From: ${b.pickup}'),
            Text('To: ${b.dropoff}'),
            if (b.details.isNotEmpty) Text('Details: ${b.details}'),
            if (b.rating != null)
              Text(
                'Rating: ${'★' * b.rating!}${b.ratingComment.isEmpty ? '' : ' "${b.ratingComment}"'}',
              ),
            if (b.isPaid && widget.session.role == Role.driver)
              const Text(
                'Paid online. Do not collect cash.',
                style: TextStyle(
                  color: Brand.blue,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (b.isPaid &&
                b.status == BookingStatus.cancelled &&
                widget.session.role == Role.admin)
              const Text(
                'Paid online, then cancelled: refund it in the PayMongo dashboard.',
                style: TextStyle(
                  color: Brand.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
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
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    if (isOnline &&
                        widget.session.role == Role.driver &&
                        b.status == BookingStatus.accepted) ...[
                      PersonPhoto(bookingId: b.id, who: 'customer', size: 40),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        b.customerMobile.isEmpty
                            ? b.customerName
                            : '${b.customerName} · ${b.customerMobile}',
                      ),
                    ),
                  ],
                ),
              ),
            Text(
              '${_payLabel(b)} · ${b.km.toStringAsFixed(1)} km · '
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

  /// Trips, earnings and average rating for the driver.
  Widget _driverSummary(List<Booking> items) {
    final mine = items.where(
      (b) =>
          b.status == BookingStatus.completed &&
          b.driverId == widget.session.id,
    );
    final rated = mine.where((b) => b.rating != null).toList();
    final stars = rated.isEmpty
        ? 'no ratings yet'
        : '${(rated.fold(0, (s, b) => s + b.rating!) / rated.length).toStringAsFixed(1)} ★ (${rated.length})';
    return Card(
      child: ListTile(
        title: Text('${mine.length} trips completed · $stars'),
        subtitle: Text(
          'Fares: ₱${mine.fold(0, (s, b) => s + b.fare)} (latest 100 bookings)',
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
          if (_isDriver) _driverSummary(items),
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
