import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../core/booking.dart';
import '../core/config.dart';
import '../core/meter.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/auth.dart';
import '../services/bookings.dart';
import '../services/geo.dart';
import '../services/notify.dart';
import '../services/tracking.dart';
import '../widgets/person_photo.dart';
import '../widgets/ride_map.dart';
import 'auth_gate.dart';
import 'chat_screen.dart';
import 'edit_booking_screen.dart';
import 'rate_dialog.dart';
import 'safety_sheets.dart';

final _never = DateTime.fromMillisecondsSinceEpoch(0);

/// The customer's live trip: finding a rider, the rider coming to the pickup
/// (with distance and arrival time), the ride itself, and changing or cancelling.
class TrackingScreen extends StatefulWidget {
  const TrackingScreen({super.key, required this.booking});
  final Booking booking;

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen> {
  static const _etaEvery = Duration(seconds: 30);

  late Booking _b = widget.booking;
  LatLng get _pickup => LatLng(_b.pickupLat, _b.pickupLng);
  LatLng get _dropoff => LatLng(_b.dropoffLat, _b.dropoffLng);

  /// Where the rider is heading: the pickup first, then the destination.
  LatLng get _target => _state == 'ongoing' ? _dropoff : _pickup;

  /// pending, accepted, arrived, ongoing, completed or cancelled.
  String get _state => _b.rawStatus.isNotEmpty ? _b.rawStatus : _b.status.name;
  bool get _riderAssigned =>
      _state == 'accepted' || _state == 'arrived' || _state == 'ongoing';
  bool get _ended => _state == 'completed' || _state == 'cancelled';

  StreamSubscription<DriverFix?>? _locationSub;
  StreamSubscription<Booking?>? _bookingSub;
  Timer? _clock;
  DriverFix? _fix;
  RouteInfo? _route;
  DateTime _etaAt = _never;
  double? _startKm;
  int _fitToken = 0;
  List<LatLng> _fit = const [];
  bool _gotFirstFix = false;
  bool _busy = false;
  bool _askedRating = false;
  int _seenMsg = 0;

  LatLng? get _driver => _fix?.point;

  // Demo mode: a made-up rider drives to the pickup so the screen can be seen.
  late final LatLng _demoStart = LatLng(
    _pickup.latitude - 0.012,
    _pickup.longitude - 0.008,
  );
  int _demoStep = 0;
  static const _demoSteps = 40;

  @override
  void initState() {
    super.initState();
    if (isOnline) {
      _bookingSub = Tracking.watchBooking(_b.id)
          .listen(_onBooking, onError: (Object _) {});
      _syncDriverStream();
    } else {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _onFix(DriverFix(_demoStart, DateTime.now())),
      );
    }
    // Refreshes the "last updated" text and drives the demo rider.
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!isOnline && _demoStep < _demoSteps) {
        _demoStep++;
        final t = _demoStep / _demoSteps;
        _onFix(
          DriverFix(
            LatLng(
              _demoStart.latitude +
                  (_pickup.latitude - _demoStart.latitude) * t,
              _demoStart.longitude +
                  (_pickup.longitude - _demoStart.longitude) * t,
            ),
            DateTime.now(),
          ),
        );
      } else if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    Notify.clearMeter();
    _locationSub?.cancel();
    _bookingSub?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  /// Follows the rider's GPS only while a rider is on the trip.
  void _syncDriverStream() {
    if (!isOnline) return;
    if (_riderAssigned && _locationSub == null) {
      _locationSub = Tracking.watchDriver(_b.id)
          .listen(_onFix, onError: (Object _) {});
    } else if (!_riderAssigned && _locationSub != null) {
      _locationSub!.cancel();
      _locationSub = null;
    }
  }

  void _onBooking(Booking? nb) {
    if (nb == null || !mounted) return;
    final stateChanged = nb.rawStatus != _b.rawStatus;
    final justAccepted =
        _b.rawStatus == 'pending' &&
        nb.rawStatus != 'pending' &&
        nb.driverName.isNotEmpty &&
        !_isEnded(nb);
    setState(() => _b = nb);
    if (nb.rawStatus == 'ongoing') {
      Notify.meter(
        '₱${meterFare(nb)}',
        '${nb.tripKm.toStringAsFixed(1)} km · fare ₱${nb.fare}',
      );
    } else if (stateChanged || _isEnded(nb)) {
      Notify.clearMeter();
    }
    if (justAccepted) {
      Notify.riderFound(
        [
          nb.driverName,
          if (nb.driverRating != null)
            '★ ${nb.driverRating!.toStringAsFixed(1)}',
          [
            nb.driverColor,
            nb.driverVehicle,
          ].where((e) => e.isNotEmpty).join(' '),
          nb.driverPlate,
        ].where((e) => e.isNotEmpty).join(' · '),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => _riderFound());
    }
    if (stateChanged) {
      _etaAt = _never;
      _route = null;
      _startKm = null;
      _recenter();
      if (_fix != null) _refreshEta();
    }
    _syncDriverStream();
    if (_state == 'completed' && !_askedRating && _b.rating == null) {
      _askedRating = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _rate());
    }
  }

  bool _isEnded(Booking b) =>
      b.rawStatus == 'completed' || b.rawStatus == 'cancelled';

  /// The moment a rider takes the booking: who is coming and what to look for.
  Future<void> _riderFound() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Rider found!',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Brand.deep,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Your rider is on the way to your pickup.',
                style: TextStyle(color: Brand.muted),
              ),
              const SizedBox(height: 16),
              PersonPhoto(bookingId: _b.id, who: 'driver', size: 84),
              const SizedBox(height: 8),
              Text(
                _b.driverName,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Brand.deep,
                ),
              ),
              Text(
                _b.driverRating == null
                    ? 'New rider'
                    : '★ ${_b.driverRating!.toStringAsFixed(1)} rating',
                style: const TextStyle(
                  color: Brand.muted,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.two_wheeler, color: Brand.blue),
                  title: Text(
                    [
                      _b.driverColor,
                      _b.driverVehicle,
                    ].where((e) => e.isNotEmpty).join(' '),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text('Motorcycle'),
                  trailing: _PlateTag(_b.driverPlate),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _onFix(DriverFix? fix) {
    if (fix == null || !mounted) return;
    setState(() {
      _fix = fix;
      _startKm ??= _km;
      if (!_gotFirstFix) {
        _gotFirstFix = true;
        _recenter();
      }
    });
    _refreshEta();
  }

  void _recenter() {
    _fit = [if (_driver != null) _driver!, _target];
    _fitToken++;
  }

  Future<void> _refreshEta() async {
    final driver = _driver;
    if (driver == null || DateTime.now().difference(_etaAt) < _etaEvery) return;
    _etaAt = DateTime.now();
    final route = await findRoute(driver, _target);
    if (mounted) setState(() => _route = route);
  }

  /// Straight-line distance for the moment before a route arrives.
  double get _straightKm {
    final d = _driver;
    if (d == null) return 0;
    return metersBetween(
          d.latitude,
          d.longitude,
          _target.latitude,
          _target.longitude,
        ) *
        1.3 /
        1000;
  }

  double get _km => _route?.km ?? _fix?.distanceKm ?? _straightKm;
  int get _minutes =>
      _route?.etaMinutes ??
      _fix?.etaMinutes ??
      max(1, roughMinutes(_straightKm).ceil());

  /// 0 when the rider was first seen, 1 when the rider is at the pickup.
  double get _progress {
    final start = _startKm;
    if (start == null || start < 0.05) return 0;
    return (1 - _km / start).clamp(0.0, 1.0);
  }

  bool get _unread =>
      (_b.lastMsgId ?? 0) > _seenMsg && _b.lastMsgSender != _b.customerId;

  Future<void> _refreshBooking() async {
    if (isOnline) {
      final fresh = await Bookings.get(_b.id);
      if (mounted) setState(() => _b = fresh);
    }
  }

  Future<void> _cancel() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cancel this booking?'),
        content: Text(
          [
            if (_state == 'pending')
              'No rider has taken it yet.'
            else
              'Your rider is already on the way.',
            if (_b.isPaid)
              'You already paid online. GelloRide will refund you.',
          ].join(' '),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Cancel booking'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    setState(() => _busy = true);
    try {
      await Bookings.cancel(_b.id);
      if (isOnline) {
        await _refreshBooking();
      } else if (mounted) {
        setState(() => _b = _b.copyWith(status: BookingStatus.cancelled));
      }
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, 'Could not cancel. Try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _edit() async {
    final changed = await Navigator.push<Booking>(
      context,
      MaterialPageRoute(builder: (_) => EditBookingScreen(booking: _b)),
    );
    if (changed == null || !mounted) return;
    setState(() {
      _b = changed;
      _etaAt = _never;
      _route = null;
      _recenter();
    });
    _refreshEta();
  }

  Future<void> _chat() async {
    setState(() => _seenMsg = _b.lastMsgId ?? 0);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          bookingId: _b.id,
          otherName: _b.driverName.isEmpty ? 'Your rider' : _b.driverName,
          asDriver: false,
        ),
      ),
    );
    if (mounted) setState(() => _seenMsg = _b.lastMsgId ?? 0);
  }

  Future<void> _rate() async {
    if (!mounted) return;
    final r = await askRating(context);
    if (r == null) return;
    try {
      await Bookings.rate(_b.id, r.stars, r.comment);
      await _refreshBooking();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  String get _headline {
    switch (_state) {
      case 'pending':
        return 'Finding your rider...';
      case 'arrived':
        return 'Your rider has arrived';
      case 'ongoing':
        return _driver == null
            ? 'On your way'
            : 'On your way · about $_minutes min left';
      case 'completed':
        return 'Trip completed';
      case 'cancelled':
        return 'Booking cancelled';
    }
    if (_driver == null) return "Waiting for your rider's GPS...";
    if (_km < 0.05) return 'Your rider has arrived';
    return etaText(_minutes);
  }

  Widget _riderCard() => Row(
    children: [
      PersonPhoto(bookingId: _b.id, who: 'driver'),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _b.driverName.isEmpty ? 'Your rider' : _b.driverName,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: Brand.deep,
              ),
            ),
            Text(
              [
                if (_b.driverRating != null)
                  '★ ${_b.driverRating!.toStringAsFixed(1)}',
                [
                  _b.driverColor,
                  _b.driverVehicle,
                ].where((e) => e.isNotEmpty).join(' '),
              ].where((e) => e.isNotEmpty).join(' · '),
              style: const TextStyle(color: Brand.muted),
            ),
            if (_b.driverPlate.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: _PlateTag(_b.driverPlate),
              ),
          ],
        ),
      ),
      if (isOnline)
        Stack(
          children: [
            IconButton.filledTonal(
              tooltip: 'Chat with your rider',
              onPressed: _chat,
              icon: const Icon(Icons.chat_bubble),
            ),
            if (_unread)
              const Positioned(
                right: 6,
                top: 6,
                child: CircleAvatar(radius: 6, backgroundColor: Brand.accent),
              ),
          ],
        ),
    ],
  );

  Widget _placeRow(IconData icon, Color color, String text) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
  );

  List<Widget> _panel() {
    final seen = _fix?.time;
    final age = seen == null ? null : DateTime.now().difference(seen);
    final stale = age != null && age > const Duration(minutes: 2);
    final showDistance = _riderAssigned && !_ended && _driver != null;
    return [
      if (!isOnline)
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Demo mode: this rider is simulated.',
            style: TextStyle(color: Brand.accent, fontWeight: FontWeight.w700),
          ),
        ),
      Text(
        _headline,
        style: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: Brand.deep,
        ),
      ),
      if (_state == 'pending') ...[
        Center(
          child: Image.asset('assets/images/mascot_waving.webp', height: 150),
        ),
        const Text(
          'Nearby riders can see your booking. You can still change it or cancel.',
          style: TextStyle(color: Brand.muted),
        ),
      ],
      if (_state == 'ongoing') MeterBar(booking: _b),
      if (showDistance) ...[
        Text(
          _state == 'ongoing'
              ? '${_km.toStringAsFixed(1)} km to your destination'
              : '${_km.toStringAsFixed(1)} km from your pickup',
          style: const TextStyle(color: Brand.muted),
        ),
        if (_state == 'accepted')
          _ArrivalTrack(progress: _progress, km: _km, minutes: _minutes),
        if (age != null)
          Text(
            stale
                ? 'Rider location is old (${agoText(age)}). They may have no signal.'
                : 'Rider location updated ${agoText(age)}',
            style: TextStyle(color: stale ? Brand.accent : Brand.muted),
          ),
      ],
      if (_riderAssigned && _b.driverName.isNotEmpty) ...[
        const SizedBox(height: 12),
        _riderCard(),
      ],
      const SizedBox(height: 12),
      _placeRow(Icons.trip_origin, Brand.blue, _b.pickup),
      _placeRow(Icons.location_on, Brand.accent, _b.dropoff),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          '₱${_b.fare} · ${_b.payment.label}'
          '${_b.isPaid ? ' (paid)' : ''}',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: Brand.deep,
          ),
        ),
      ),
      if (_ended)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => ReceiptScreen(booking: _b)),
            ),
            icon: const Icon(Icons.receipt_long),
            label: const Text('View receipt'),
          ),
        ),
      if (_state == 'completed' && _b.rating == null && isOnline)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: FilledButton.tonal(
            onPressed: _rate,
            child: const Text('Rate your rider'),
          ),
        ),
      if (_state == 'cancelled' && _b.isPaid)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'You paid online, so GelloRide will refund you.',
            style: TextStyle(color: Brand.accent),
          ),
        ),
      if (!_ended && isOnline)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _edit,
                  icon: const Icon(Icons.edit_location_alt),
                  label: const Text('Change'),
                ),
              ),
              if (_state != 'ongoing') ...[
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Brand.accent,
                    ),
                    onPressed: _busy ? null : _cancel,
                    icon: const Icon(Icons.close),
                    label: const Text('Cancel'),
                  ),
                ),
              ],
            ],
          ),
        ),
    ];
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
                  from: _pickup,
                  to: _dropoff,
                  route: _riderAssigned ? _route?.points : null,
                  driver: _riderAssigned ? _driver : null,
                  fit: _fit,
                  fitToken: _fitToken,
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Brand.deep,
                          ),
                          tooltip: 'Back',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back),
                        ),
                        const Spacer(),
                        IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: Brand.accent,
                            foregroundColor: Colors.white,
                          ),
                          tooltip: 'Safety (SOS)',
                          onPressed: () => showSafetyMenu(context, booking: _b),
                          icon: const Icon(Icons.sos),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Brand.deep,
                          ),
                          tooltip: 'Show rider and pickup',
                          onPressed: () => setState(_recenter),
                          icon: const Icon(Icons.center_focus_strong),
                        ),
                      ],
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
                constraints: BoxConstraints(maxHeight: height * 0.6),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _panel(),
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

class _PlateTag extends StatelessWidget {
  const _PlateTag(this.plate);
  final String plate;

  @override
  Widget build(BuildContext context) => plate.isEmpty
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            border: Border.all(color: Brand.deep),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            plate,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
        );
}

/// The running fare meter. It starts when the rider starts the trip. The
/// server adds up the distance from the rider's GPS, so it cannot be faked.
class MeterBar extends StatelessWidget {
  const MeterBar({required this.booking});
  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final started = booking.startedAt;
    final elapsed = started == null
        ? Duration.zero
        : DateTime.now().difference(started);
    final km = booking.tripKm;
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(elapsed.inMinutes)}:${two(elapsed.inSeconds % 60)}';
    Widget cell(String label, String value) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Brand.deep,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          const Text('FARE METER', style: TextStyle(color: Colors.white70)),
          Text(
            '₱${meterFare(booking)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              cell('Distance', '${km.toStringAsFixed(1)} km'),
              cell('Time', time),
              cell('Fare', '₱${booking.fare}'),
            ],
          ),
        ],
      ),
    );
  }
}

/// The mascot slides along a line towards the pickup pin as the rider gets closer.
class _ArrivalTrack extends StatelessWidget {
  const _ArrivalTrack({
    required this.progress,
    required this.km,
    required this.minutes,
  });
  final double progress;
  final double km;
  final int minutes;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            const avatar = 44.0;
            final room = box.maxWidth - avatar;
            return SizedBox(
              height: 58,
              child: Stack(
                children: [
                  Positioned(
                    left: avatar / 2,
                    right: avatar / 2,
                    top: 46,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        backgroundColor: Brand.ice,
                        color: Brand.blue,
                      ),
                    ),
                  ),
                  const Positioned(
                    right: 8,
                    top: 8,
                    child: Icon(
                      Icons.location_on,
                      color: Brand.accent,
                      size: 34,
                    ),
                  ),
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOut,
                    left: room * progress,
                    top: 0,
                    child: Container(
                      width: avatar,
                      height: avatar,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: Brand.blue, width: 2),
                      ),
                      child: Image.asset('assets/images/rider.png'),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        Row(
          children: [
            const Text('Your rider', style: TextStyle(color: Brand.muted)),
            const Spacer(),
            Text(
              '${km.toStringAsFixed(1)} km · $minutes min',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Brand.deep,
              ),
            ),
            const Spacer(),
            const Text('Pickup', style: TextStyle(color: Brand.muted)),
          ],
        ),
      ],
    ),
  );
}

/// The running meter: counts up with the real distance from the base fare,
/// but never goes above the fare fixed at booking, so the customer and the
/// rider always see the same final amount.
int meterFare(Booking b) {
  final r = rates[b.service];
  if (r == null) return b.fare;
  final running = r.fare(b.tripKm, Duration.zero, b.stores);
  return running < b.fare ? running : b.fare;
}
