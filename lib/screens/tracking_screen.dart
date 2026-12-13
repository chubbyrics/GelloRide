import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/booking.dart';
import '../core/meter.dart';
import '../core/theme.dart';
import '../services/auth.dart';
import '../services/geo.dart';
import '../services/tracking.dart';
import '../widgets/ride_map.dart';

/// Shows where the rider is and when they will arrive at the pickup point.
class TrackingScreen extends StatefulWidget {
  const TrackingScreen({super.key, required this.booking});
  final Booking booking;

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen> {
  static const _etaEvery = Duration(seconds: 30);

  late final LatLng _pickup = LatLng(
    widget.booking.pickupLat,
    widget.booking.pickupLng,
  );
  late final LatLng _dropoff = LatLng(
    widget.booking.dropoffLat,
    widget.booking.dropoffLng,
  );

  StreamSubscription<DriverFix?>? _locationSub;
  StreamSubscription<BookingStatus?>? _statusSub;
  Timer? _clock;
  LatLng? _driver;
  DateTime? _seen;
  RouteInfo? _route;
  DateTime _etaAt = DateTime.fromMillisecondsSinceEpoch(0);
  BookingStatus _status = BookingStatus.accepted;
  int _fitToken = 0;
  List<LatLng> _fit = const [];
  bool _gotFirstFix = false;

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
      _locationSub = Tracking.watchDriver(widget.booking.id)
          .listen(_onFix, onError: (Object _) {});
      _statusSub = Tracking.watchStatus(widget.booking.id).listen((s) {
        if (s != null && mounted) setState(() => _status = s);
      }, onError: (Object _) {});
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
    _locationSub?.cancel();
    _statusSub?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  void _onFix(DriverFix? fix) {
    if (fix == null || !mounted) return;
    setState(() {
      _driver = fix.point;
      _seen = fix.time;
      if (!_gotFirstFix) {
        _gotFirstFix = true;
        _recenter();
      }
    });
    _refreshEta();
  }

  Future<void> _emergency() async {
    final call = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Call 911?'),
        content: const Text('Use this only in an emergency.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Call 911'),
          ),
        ],
      ),
    );
    if (call == true) await launchUrl(Uri.parse('tel:911'));
  }

  void _recenter() {
    _fit = [if (_driver != null) _driver!, _pickup];
    _fitToken++;
  }

  Future<void> _refreshEta() async {
    final driver = _driver;
    if (driver == null || DateTime.now().difference(_etaAt) < _etaEvery) return;
    _etaAt = DateTime.now();
    final route = await findRoute(driver, _pickup);
    if (mounted) setState(() => _route = route);
  }

  /// Straight-line distance for the moment before a route arrives.
  double get _fallbackKm {
    final d = _driver;
    if (d == null) return 0;
    return metersBetween(
          d.latitude,
          d.longitude,
          _pickup.latitude,
          _pickup.longitude,
        ) *
        1.3 /
        1000;
  }

  @override
  Widget build(BuildContext context) {
    final seen = _seen;
    final age = seen == null ? null : DateTime.now().difference(seen);
    final stale = age != null && age > const Duration(minutes: 2);
    final route = _route;
    final km = route?.km ?? _fallbackKm;
    final minutes = route?.etaMinutes ?? max(1, roughMinutes(km).ceil());
    final ended =
        _status == BookingStatus.completed ||
        _status == BookingStatus.cancelled;

    final String headline;
    if (ended) {
      headline = _status == BookingStatus.completed
          ? 'Trip completed'
          : 'Booking cancelled';
    } else if (_driver == null) {
      headline = 'Waiting for your rider\'s GPS...';
    } else if (km < 0.05) {
      headline = 'Your rider has arrived';
    } else {
      headline = etaText(minutes);
    }

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                RideMap(
                  from: _pickup,
                  to: _dropoff,
                  route: null,
                  driver: _driver,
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
                          tooltip: 'Emergency (911)',
                          onPressed: _emergency,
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
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isOnline)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Demo mode: this rider is simulated.',
                          style: TextStyle(
                            color: Brand.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    Text(
                      headline,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Brand.deep,
                      ),
                    ),
                    if (!ended && _driver != null)
                      Text(
                        '${km.toStringAsFixed(1)} km from your pickup'
                        '${route == null || route.isRough ? ' (rough guess)' : ''}',
                        style: const TextStyle(color: Brand.muted),
                      ),
                    if (age != null && !ended)
                      Text(
                        stale
                            ? 'Rider location is old (${agoText(age)}). They may have no signal.'
                            : 'Rider location updated ${agoText(age)}',
                        style: TextStyle(
                          color: stale ? Brand.accent : Brand.muted,
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(
                          Icons.trip_origin,
                          color: Brand.blue,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.booking.pickup,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on,
                          color: Brand.accent,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.booking.dropoff,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
