import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/booking.dart';
import '../core/config.dart';
import '../core/fare.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/auth.dart';
import '../services/bookings.dart';
import '../services/payments.dart';
import '../services/geo.dart';
import '../widgets/ride_map.dart';
import 'auth_gate.dart';
import 'booking_list.dart';
import 'customer_screen.dart';
import 'payments.dart';

class BookingScreen extends StatefulWidget {
  const BookingScreen({
    super.key,
    required this.service,
    required this.session,
  });
  final Service service;
  final Session session;

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  /// Index 0 is the starting point, 1 is the destination.
  final List<Place?> _places = [null, null];
  int _active = 0;
  RouteInfo? _route;
  bool _busy = false;
  int _request = 0;
  Payment _payment = Payment.cash;

  String _title(int i) {
    final buying = widget.service == Service.pabili;
    if (i == 0) return buying ? 'Where to buy' : 'Starting point';
    return buying ? 'Deliver to' : 'Destination';
  }

  void _say(String text) {
    if (mounted) toast(context, text);
  }

  Future<void> _setPlace(int i, Place place) async {
    final request = ++_request;
    setState(() {
      _places[i] = place;
      _route = null;
      if (i == 0 && _places[1] == null) _active = 1;
    });
    final from = _places[0], to = _places[1];
    if (from == null || to == null) {
      setState(() => _busy = false);
      return;
    }
    setState(() => _busy = true);
    final route = await findRoute(from.point, to.point);
    if (!mounted || request != _request) return;
    setState(() {
      _route = route;
      _busy = false;
    });
  }

  Future<void> _useMyLocation(int i) async {
    final problem = await locationProblem();
    if (problem != null) return _say(problem);
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      await _setPlace(
        i,
        Place('My current location', LatLng(p.latitude, p.longitude)),
      );
    } catch (_) {
      _say('Could not get your location. Try again outdoors.');
    }
  }

  Future<void> _search(int i) async {
    setState(() => _active = i);
    final place = await showModalBottomSheet<Place>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SearchSheet(title: _title(i)),
    );
    if (place != null && mounted) await _setPlace(i, place);
  }

  /// Lets the customer pick a point by search, GPS or a pin on the map.
  Future<void> _choose(int i) async {
    setState(() => _active = i);
    final how = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.search),
              title: const Text('Search a place'),
              onTap: () => Navigator.pop(c, 'search'),
            ),
            ListTile(
              leading: const Icon(Icons.my_location),
              title: const Text('Use my current location'),
              onTap: () => Navigator.pop(c, 'gps'),
            ),
            ListTile(
              leading: const Icon(Icons.push_pin),
              title: const Text('Pin on the map'),
              subtitle: const Text('Tap the exact spot on the map'),
              onTap: () => Navigator.pop(c, 'pin'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (how) {
      case 'search':
        await _search(i);
      case 'gps':
        await _useMyLocation(i);
      case 'pin':
        _say('Tap the map to set: ${_title(i)}');
    }
  }

  Widget _placeRow(int i) => ListTile(
    dense: true,
    selected: _active == i,
    selectedTileColor: Brand.ice,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    leading: Icon(
      i == 0 ? Icons.trip_origin : Icons.location_on,
      color: i == 0 ? Brand.blue : Brand.accent,
    ),
    title: Text(
      _places[i]?.name ?? _title(i),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    onTap: () => _choose(i),
    trailing: IconButton(
      tooltip: 'Use my location',
      onPressed: () => _useMyLocation(i),
      icon: const Icon(Icons.my_location),
    ),
  );

  Future<void> _review() async {
    final from = _places[0], to = _places[1], route = _route;
    if (from == null || to == null || route == null) return;
    final booked = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ConfirmSheet(
        service: widget.service,
        session: widget.session,
        from: from,
        to: to,
        km: route.km,
        payment: _payment,
      ),
    );
    if (booked == true && mounted) Navigator.pop(context, true);
  }

  Widget _fare() {
    final route = _route;
    if (_busy) return const LinearProgressIndicator();
    if (route == null) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: Text(
          'Tap the map or search to see your fare.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Brand.muted),
        ),
      );
    }
    return Card(
      color: Brand.ice,
      child: ListTile(
        leading: Icon(serviceIcons[widget.service], color: Brand.blue),
        title: Text(
          widget.service.label,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          '${route.km.toStringAsFixed(1)} km'
          '${route.isRough ? ' (rough guess)' : ''}',
        ),
        trailing: Text(
          '₱${rates[widget.service]!.fare(route.km)}',
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: Brand.deep,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                RideMap(
                  from: _places[0]?.point,
                  to: _places[1]?.point,
                  route: _route?.points,
                  onTap: (point) =>
                      _setPlace(_active, Place('Pinned on map', point)),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Brand.deep,
                      ),
                      tooltip: 'Back',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Material(
            color: Colors.white,
            elevation: 12,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height * 0.55),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _placeRow(0),
                      _placeRow(1),
                      Padding(
                        padding: const EdgeInsets.only(left: 16, top: 2),
                        child: Text(
                          'Tap the map to place: ${_title(_active)}',
                          style: const TextStyle(
                            color: Brand.muted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _fare(),
                      ListTile(
                        dense: true,
                        leading: Icon(paymentIcons[_payment]),
                        title: Text(_payment.label),
                        trailing: const Text(
                          'Change',
                          style: TextStyle(color: Brand.blue),
                        ),
                        onTap: () async {
                          final p = await pickPayment(context, _payment);
                          if (p != null && mounted) {
                            setState(() => _payment = p);
                          }
                        },
                      ),
                      FilledButton(
                        onPressed: _route == null ? null : _review,
                        child: const Text('Review booking'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows the full price before the customer can book.
class _ConfirmSheet extends StatefulWidget {
  const _ConfirmSheet({
    required this.service,
    required this.session,
    required this.from,
    required this.to,
    required this.km,
    required this.payment,
  });

  final Service service;
  final Session session;
  final Place from, to;
  final double km;
  final Payment payment;

  @override
  State<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends State<_ConfirmSheet> {
  final _form = GlobalKey<FormState>();
  final _mobile = TextEditingController();
  final _details = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted && _mobile.text.isEmpty) {
        _mobile.text = prefs.getString('mobile:${widget.session.id}') ?? '';
      }
    });
  }

  @override
  void dispose() {
    _mobile.dispose();
    _details.dispose();
    super.dispose();
  }

  Booking _booking() => Booking(
    id: DateTime.now().microsecondsSinceEpoch.toString(),
    customerId: widget.session.id,
    customerName: widget.session.name,
    customerMobile: _mobile.text.trim(),
    service: widget.service,
    pickup: widget.from.name,
    pickupLat: widget.from.point.latitude,
    pickupLng: widget.from.point.longitude,
    dropoff: widget.to.name,
    dropoffLat: widget.to.point.latitude,
    dropoffLng: widget.to.point.longitude,
    details: _details.text.trim(),
    km: widget.km,
    fare: rates[widget.service]!.fare(widget.km),
    payment: widget.payment,
    createdAt: DateTime.now(),
  );

  Future<void> _book() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final booking = _booking();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'mobile:${widget.session.id}',
      booking.customerMobile,
    );
    try {
      final id = await Bookings.create(booking);
      if (Payments.isOnlineMethod(booking.payment)) {
        final problem = await Payments.pay(id, booking.payment);
        if (problem != null && mounted) {
          toast(
            context,
            'Booking sent. $problem You can pay from Activity (Pay now).',
          );
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e is ApiError && !e.offline) {
        toast(context, e.message);
        return;
      }
      final text = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Could not book online'),
          content: const Text('Check your internet, or send it by text.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Try again later'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Send by text'),
            ),
          ],
        ),
      );
      if (text == true && mounted) {
        await sendBooking(context, messageFor(booking), false);
      }
    }
  }

  Widget _line(String label, double amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text('₱${amount.toStringAsFixed(2)}'),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rate = rates[widget.service]!;
    final extra = widget.km > rate.includedKm ? widget.km - rate.includedKm : 0;
    final total = rate.fare(widget.km);
    final detailsHint = switch (widget.service) {
      Service.sakay => 'Notes for the rider (optional)',
      Service.pabili => 'What should we buy?',
      Service.padala => 'Item, receiver name and number',
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Estimated price',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              _line('Base fare', rate.base),
              _line('Extra ${extra.toStringAsFixed(1)} km', extra * rate.perKm),
              if (rate.serviceFee > 0) _line('Service fee', rate.serviceFee),
              const Divider(),
              Row(
                children: [
                  const Expanded(child: Text('Total (rounded up)')),
                  Text(
                    '₱$total',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: Brand.deep,
                    ),
                  ),
                ],
              ),
              Text(
                '${widget.payment.label}: ${paymentHint(widget.payment)}'
                '${widget.service == Service.pabili ? '\nCost of items is not included.' : ''}',
                style: const TextStyle(color: Brand.muted),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _mobile,
                keyboardType: TextInputType.phone,
                validator: (v) => RegExp(r'^09\d{9}$').hasMatch(v?.trim() ?? '')
                    ? null
                    : 'Use an 11-digit number starting with 09',
                decoration: const InputDecoration(
                  labelText: 'Your mobile number',
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _details,
                minLines: 1,
                maxLines: 4,
                validator: (v) =>
                    widget.service != Service.sakay && (v ?? '').trim().isEmpty
                    ? 'Required'
                    : null,
                decoration: InputDecoration(labelText: detailsHint),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _book,
                child: Text('Book now · ₱$total'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.title});
  final String title;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  List<Place> _results = [];
  String _status = 'Type a place or barangay, then press search.';

  // Search runs on submit only, as the free search service requires.
  Future<void> _run(String query) async {
    if (query.trim().isEmpty) return;
    setState(() => _status = 'Searching...');
    try {
      final results = await searchPlaces(query.trim());
      if (!mounted) return;
      setState(() {
        _results = results;
        _status = results.isEmpty
            ? 'Nothing found. Close this and tap the map instead.'
            : '';
      });
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'Search failed. Check your internet.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      16,
      16,
      MediaQuery.viewInsetsOf(context).bottom + 16,
    ),
    child: Column(
      children: [
        TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: _run,
          decoration: InputDecoration(labelText: widget.title),
        ),
        if (_status.isNotEmpty)
          Padding(padding: const EdgeInsets.all(12), child: Text(_status)),
        Expanded(
          child: ListView(
            children: [
              for (final p in _results)
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(p.name),
                  onTap: () => Navigator.pop(context, p),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
