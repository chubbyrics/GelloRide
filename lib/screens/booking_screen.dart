import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/booking.dart';
import '../core/config.dart';
import '../core/fare.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/auth.dart';
import '../services/bookings.dart';
import '../services/fares.dart';
import '../services/promo.dart';
import '../services/payments.dart';
import '../services/geo.dart';
import '../widgets/ride_map.dart';
import 'auth_gate.dart';
import 'booking_list.dart';
import 'customer_screen.dart';
import 'payments.dart';
import 'place_picker.dart';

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

  /// The server's price for this trip (null until it answers).
  int? _serverFare;
  bool _busy = false;
  int _request = 0;
  Payment _payment = Payment.cash;
  LatLng? _me;
  int _fitToken = 0;
  List<LatLng> _fit = const [];

  @override
  void initState() {
    super.initState();
    _autoLocate();
    Promo.load().then((p) {
      if (mounted) setState(() => _promo = p);
    });
  }

  /// Set while this passenger can still use the first-ride promo.
  Promo? _promo;

  /// Uses the customer's real GPS as the starting point as soon as the screen opens.
  Future<void> _autoLocate() async {
    final here = await myLocationPlace();
    if (here == null || !mounted) return;
    setState(() {
      _me = here.point;
      _fit = [here.point];
      _fitToken++;
    });
    // Pabili starts at the shop, so only the other services get GPS as the start.
    if (_places[0] == null && widget.service != Service.pabili) {
      await _setPlace(0, here);
    }
  }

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
      _serverFare = null;
      _busy = false;
    });
    final fare = await Fares.estimate(
      service: widget.service,
      km: route.km,
      from: from,
      to: to,
    );
    if (mounted && request == _request && fare != null) {
      setState(() => _serverFare = fare);
    }
  }

  Future<void> _useMyLocation(int i) async {
    final here = await myLocationPlace();
    if (!mounted) return;
    if (here == null) {
      return _say('Could not get your location. Turn on GPS and try again.');
    }
    setState(() => _me = here.point);
    await _setPlace(i, here);
  }

  /// Lets the customer pick a point: our places, search, GPS or a pin.
  Future<void> _choose(int i) async {
    setState(() => _active = i);
    final place = await pickPlace(context, title: _title(i), near: _me);
    if (place != null && mounted) await _setPlace(i, place);
  }

  /// A tap on the map: use the spot now, then look up its street name.
  Future<void> _pin(int i, LatLng point) async {
    await _setPlace(i, Place('Pinned location', point, kind: 'pin'));
    final name = await reverseName(point);
    if (!mounted || _places[i]?.point != point) return;
    setState(() => _places[i] = Place(name, point, kind: 'pin'));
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
    final bookedId = await showModalBottomSheet<String>(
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
    if (bookedId != null && mounted) Navigator.pop(context, bookedId);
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
        trailing: Builder(
          builder: (_) {
            final gross = _serverFare ?? rates[widget.service]!.fare(route.km);
            final off = _promo?.discount(gross) ?? 0;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '₱${gross - off}',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: Brand.deep,
                  ),
                ),
                if (off > 0)
                  Text(
                    '${_promo!.pct}% off your first 3 trips',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Brand.blue,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            );
          },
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
                  me: _me,
                  fit: _fit,
                  fitToken: _fitToken,
                  initialCenter: _me,
                  onTap: (point) => _pin(_active, point),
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
  int _stores = 1;

  /// The server's price for this trip and number of shops.
  int? _serverFare;

  /// Set while this passenger can still use the first-ride promo.
  Promo? _promo;

  Future<void> _loadFare() async {
    final fare = await Fares.estimate(
      service: widget.service,
      km: widget.km,
      from: widget.from,
      to: widget.to,
      stores: _stores,
    );
    if (mounted && fare != null) setState(() => _serverFare = fare);
  }

  final _form = GlobalKey<FormState>();
  final _mobile = TextEditingController();
  final _details = TextEditingController();
  bool _busy = false;

  /// One key per screen: a double tap or a retry after a bad connection never
  /// makes two bookings.
  late final String _attempt =
      '${widget.session.id}-${DateTime.now().microsecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    _loadFare();
    Promo.load().then((p) {
      if (mounted) setState(() => _promo = p);
    });
    SharedPreferences.getInstance().then((prefs) {
      if (mounted && _mobile.text.isEmpty) {
        _mobile.text = widget.session.phone.isNotEmpty
            ? widget.session.phone
            : prefs.getString('mobile:${widget.session.id}') ?? '';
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
    customerMobile: isOnline ? widget.session.phone : _mobile.text.trim(),
    service: widget.service,
    pickup: widget.from.name,
    pickupLat: widget.from.point.latitude,
    pickupLng: widget.from.point.longitude,
    dropoff: widget.to.name,
    dropoffLat: widget.to.point.latitude,
    dropoffLng: widget.to.point.longitude,
    details: _details.text.trim(),
    km: widget.km,
    fare: rates[widget.service]!.fare(widget.km, Duration.zero, _stores),
    stores: _stores,
    payment: widget.payment,
    createdAt: DateTime.now(),
  );

  Future<void> _book() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final booking = _booking();
    final prefs = await SharedPreferences.getInstance();
    if (!isOnline) {
      await prefs.setString(
        'mobile:${widget.session.id}',
        booking.customerMobile,
      );
    }
    try {
      final id = await Bookings.create(booking, key: _attempt);
      if (Payments.isOnlineMethod(booking.payment)) {
        final problem = await Payments.pay(id, booking.payment);
        if (problem != null && mounted) {
          toast(
            context,
            'Booking sent. $problem You can pay from Activity (Pay now).',
          );
        }
      }
      if (mounted) Navigator.pop(context, id);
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
    final gross = _serverFare ?? rate.fare(widget.km, Duration.zero, _stores);
    final off = _promo?.discount(gross) ?? 0;
    final total = gross - off;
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
              if (rate.steps(widget.km) > 0)
                _line(
                  'Distance past ${rate.includedKm.toStringAsFixed(0)} km',
                  rate.steps(widget.km) * rate.perStep,
                ),
              _line(
                widget.service == Service.pabili
                    ? 'Service fee ($_stores shop${_stores == 1 ? '' : 's'})'
                    : 'Service fee',
                rate.fee(_stores),
              ),
              if (off > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'New passenger promo (${_promo!.pct}% off)',
                        style: const TextStyle(
                          color: Brand.blue,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '-₱$off',
                        style: const TextStyle(
                          color: Brand.blue,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              if (widget.service == Service.pabili)
                Row(
                  children: [
                    const Expanded(child: Text('How many shops?')),
                    IconButton(
                      onPressed: _stores > 1
                          ? () {
                              setState(() {
                                _stores--;
                                _serverFare = null;
                              });
                              _loadFare();
                            }
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text(
                      '$_stores',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    IconButton(
                      onPressed: _stores < 10
                          ? () {
                              setState(() {
                                _stores++;
                                _serverFare = null;
                              });
                              _loadFare();
                            }
                          : null,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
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
                '\nThe service fee helps maintain the GelloRide app. Tolls, parking and ferry fees are paid by you on top of the fare. You may tip the rider.'
                '${widget.service == Service.pabili ? '\nCost of items is not included.' : ''}',
                style: const TextStyle(color: Brand.muted),
              ),
              const SizedBox(height: 12),
              if (!isOnline) ...[
                TextFormField(
                  controller: _mobile,
                  keyboardType: TextInputType.phone,
                  validator: (v) =>
                      RegExp(r'^09\d{9}$').hasMatch(v?.trim() ?? '')
                      ? null
                      : 'Use an 11-digit number starting with 09',
                  decoration: const InputDecoration(
                    labelText: 'Your mobile number',
                  ),
                ),
                const SizedBox(height: 10),
              ],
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
