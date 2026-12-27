import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/booking.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/auth.dart';
import '../services/safety.dart';
import 'auth_gate.dart';

/// The safety menu behind the red SOS button on a trip.
Future<void> showSafetyMenu(BuildContext context, {Booking? booking}) {
  final active =
      booking != null &&
      const ['pending', 'accepted', 'arrived', 'ongoing'].contains(
        booking.rawStatus.isEmpty ? booking.status.name : booking.rawStatus,
      );
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Safety',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Brand.deep,
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.call, color: Brand.accent),
              title: const Text('Call 911'),
              subtitle: const Text('For an emergency.'),
              onTap: () {
                Navigator.pop(c);
                launchUrl(Uri.parse('tel:911'));
              },
            ),
            if (isOnline)
              ListTile(
                leading: const Icon(Icons.sos, color: Brand.accent),
                title: const Text('Alert GelloRide'),
                subtitle: const Text(
                  'Sends your live GPS position to the GelloRide team now.',
                ),
                onTap: () async {
                  Navigator.pop(context);
                  try {
                    await Safety.sos(bookingId: booking?.id);
                    if (context.mounted) {
                      toast(
                        context,
                        'GelloRide has your location. Call 911 if you are in danger.',
                      );
                    }
                  } catch (_) {
                    if (context.mounted) {
                      toast(context, 'Could not send. Call 911 or try again.');
                    }
                  }
                },
              ),
            if (isOnline && active && booking.rawStatus != 'pending')
              ListTile(
                leading: const Icon(Icons.share_location, color: Brand.blue),
                title: const Text('Share my trip'),
                subtitle: const Text(
                  'A link for family or friends to follow you live. It stops when the trip ends.',
                ),
                onTap: () async {
                  Navigator.pop(c);
                  try {
                    await Safety.shareTrip(booking.id);
                  } on ApiError catch (e) {
                    if (context.mounted) toast(context, e.message);
                  } catch (_) {
                    if (context.mounted) {
                      toast(context, 'Could not make the link.');
                    }
                  }
                },
              ),
            if (isOnline && booking != null)
              ListTile(
                leading: const Icon(Icons.flag, color: Brand.blue),
                title: const Text('Report a problem'),
                onTap: () {
                  Navigator.pop(c);
                  showReportDialog(context, booking);
                },
              ),
          ],
        ),
      ),
    ),
  );
}

const _kinds = {
  'safety': 'I felt unsafe',
  'behavior': 'Rude or bad behavior',
  'fare': 'Fare problem',
  'lost_item': 'Lost item',
  'app': 'App problem',
  'other': 'Something else',
};

Future<void> showReportDialog(BuildContext context, Booking booking) async {
  var kind = 'safety';
  final message = TextEditingController();
  final send = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Report a problem'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: kind,
                items: [
                  for (final e in _kinds.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => kind = v ?? kind),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: message,
                maxLines: 4,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'What happened?',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Send'),
          ),
        ],
      ),
    ),
  );
  final text = message.text;
  message.dispose();
  if (send != true || !context.mounted) return;
  try {
    await Safety.report(booking.id, kind, text);
    if (context.mounted)
      toast(context, 'Thank you. GelloRide will look into it.');
  } on ApiError catch (e) {
    if (context.mounted) toast(context, e.message);
  } catch (_) {
    if (context.mounted) toast(context, 'Could not send. Try again.');
  }
}

/// A simple receipt for a finished trip.
class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key, required this.booking});
  final Booking booking;

  Widget _row(String a, String b, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(a, style: const TextStyle(color: Brand.muted)),
        ),
        Expanded(
          flex: 3,
          child: Text(
            b,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              fontSize: bold ? 20 : 15,
              color: Brand.deep,
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final t = b.createdAt;
    final done = b.status == BookingStatus.completed;
    final no = b.id.length > 8 ? b.id.substring(0, 8).toUpperCase() : b.id;
    return Scaffold(
      appBar: AppBar(title: const Text('Trip receipt')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Text(
              done
                  ? 'Thank you for riding with GelloRide'
                  : 'This trip was cancelled',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Brand.deep,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _row('Receipt no.', no),
                  _row(
                    'Date',
                    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
                        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
                  ),
                  _row('Service', b.service.label),
                  _row('From', b.pickup),
                  _row('To', b.dropoff),
                  _row('Distance', '${b.km.toStringAsFixed(1)} km'),
                  if (b.driverName.isNotEmpty) _row('Rider', b.driverName),
                  if (b.driverPlate.isNotEmpty)
                    _row(
                      'Motorcycle',
                      [
                        b.driverColor,
                        b.driverVehicle,
                        b.driverPlate,
                      ].where((e) => e.isNotEmpty).join(' · '),
                    ),
                  _row('Payment', b.payment.label),
                  const Divider(),
                  if (b.serviceFee > 0) ...[
                    _row('Fare', '₱${b.fare + b.discount - b.serviceFee}'),
                    _row('Service fee', '₱${b.serviceFee}'),
                  ],
                  if (b.discount > 0)
                    _row('New passenger promo', '-₱${b.discount}'),
                  _row(done ? 'Total paid' : 'Total', '₱${b.fare}', bold: true),
                  if (b.serviceFee > 0)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'The service fee helps maintain and run the GelloRide app.',
                        style: TextStyle(color: Brand.muted, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (isOnline) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => showReportDialog(context, b),
              icon: const Icon(Icons.flag),
              label: const Text('Report a problem with this trip'),
            ),
          ],
        ],
      ),
    );
  }
}
