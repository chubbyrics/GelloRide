import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../core/booking.dart';
import '../core/config.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/bookings.dart';
import '../services/geo.dart';
import 'auth_gate.dart';
import 'payments.dart';
import 'place_picker.dart';

/// The customer changes a trip. Before a rider accepts anything can change;
/// afterwards only the destination and the note (the rider is already on the way).
class EditBookingScreen extends StatefulWidget {
  const EditBookingScreen({super.key, required this.booking});
  final Booking booking;

  @override
  State<EditBookingScreen> createState() => _EditBookingScreenState();
}

class _EditBookingScreenState extends State<EditBookingScreen> {
  late Place _pickup = Place(
    widget.booking.pickup,
    LatLng(widget.booking.pickupLat, widget.booking.pickupLng),
  );
  late Place _drop = Place(
    widget.booking.dropoff,
    LatLng(widget.booking.dropoffLat, widget.booking.dropoffLng),
  );
  late final _note = TextEditingController(text: widget.booking.details);
  late Payment _payment = widget.booking.payment;
  late double _km = widget.booking.km;
  bool _pickupChanged = false;
  bool _dropChanged = false;
  bool _busy = false;
  int _request = 0;

  bool get _waiting => widget.booking.rawStatus == 'pending';
  bool get _canChangePayment =>
      _waiting && widget.booking.paymentStatus == 'unpaid';
  int get _fare => rates[widget.booking.service]!.fare(
    _km,
    Duration.zero,
    widget.booking.stores,
  );

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _change(bool isPickup) async {
    final place = await pickPlace(
      context,
      title: isPickup ? 'New pickup' : 'New destination',
      near: isPickup ? _pickup.point : _drop.point,
    );
    if (place == null || !mounted) return;
    final request = ++_request;
    setState(() {
      if (isPickup) {
        _pickup = place;
        _pickupChanged = true;
      } else {
        _drop = place;
        _dropChanged = true;
      }
      _busy = true;
    });
    final route = await findRoute(_pickup.point, _drop.point);
    if (!mounted || request != _request) return;
    setState(() {
      _km = route.km;
      _busy = false;
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final b = widget.booking;
    try {
      final changed = await Bookings.edit(
        b.id,
        pickup: _pickupChanged ? _pickup : null,
        drop: _dropChanged ? _drop : null,
        km: _pickupChanged || _dropChanged ? _km : null,
        note: _note.text.trim() == b.details ? null : _note.text.trim(),
        payment: _payment == b.payment ? null : _payment,
      );
      if (!mounted) return;
      toast(context, 'Booking updated. Your rider can see the change.');
      Navigator.pop(context, changed);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context, 'Could not save. Try again.');
    }
  }

  Widget _placeTile(bool isPickup) {
    final place = isPickup ? _pickup : _drop;
    final editable = !isPickup || _waiting;
    return ListTile(
      leading: Icon(
        isPickup ? Icons.trip_origin : Icons.location_on,
        color: isPickup ? Brand.blue : Brand.accent,
      ),
      title: Text(place.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(isPickup ? 'Pickup' : 'Destination'),
      trailing: editable
          ? const Text('Change', style: TextStyle(color: Brand.blue))
          : const Icon(Icons.lock_outline, color: Brand.muted),
      onTap: editable ? () => _change(isPickup) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final paidLocked =
        b.paymentStatus != 'unpaid' && (_pickupChanged || _dropChanged);
    return Scaffold(
      appBar: AppBar(title: const Text('Change booking')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            _waiting ? 'No rider yet, so you can change anything.' : 'Your rider is already on the way. You can change the destination and the note. To change the pickup, cancel and book again.',
            style: const TextStyle(color: Brand.muted),
          ),
          const SizedBox(height: 8),
          _placeTile(true),
          _placeTile(false),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            minLines: 1,
            maxLines: 4,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Notes for the rider'),
          ),
          ListTile(
            leading: Icon(paymentIcons[_payment]),
            title: Text(_payment.label),
            trailing: _canChangePayment
                ? const Text('Change', style: TextStyle(color: Brand.blue))
                : const Icon(Icons.lock_outline, color: Brand.muted),
            onTap: _canChangePayment
                ? () async {
                    final p = await pickPayment(context, _payment);
                    if (p != null && mounted) setState(() => _payment = p);
                  }
                : null,
          ),
          Card(
            color: Brand.ice,
            child: ListTile(
              title: Text('${_km.toStringAsFixed(1)} km'),
              subtitle: Text(
                _pickupChanged || _dropChanged
                    ? 'Was ₱${b.fare}. The final price is confirmed when you save.'
                    : 'Current price',
              ),
              trailing: Text(
                '₱$_fare',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Brand.deep,
                ),
              ),
            ),
          ),
          if (paidLocked)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'This booking is already paid. The price cannot change, so the server may refuse a different distance.',
                style: TextStyle(color: Brand.accent),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: const Text('Save changes'),
          ),
        ],
      ),
    );
  }
}
