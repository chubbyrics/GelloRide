import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/booking.dart';
import '../core/meter.dart';
import '../core/theme.dart';
import '../services/api.dart';
import '../services/auth.dart';
import '../services/bookings.dart';
import '../services/geo.dart';
import '../services/tracking.dart';
import '../widgets/cancel_reason.dart';
import '../widgets/person_photo.dart';
import '../widgets/ride_map.dart';
import 'auth_gate.dart';
import 'chat_screen.dart';
import 'safety_sheets.dart';
import 'tracking_screen.dart' show MeterBar;

/// The rider's navigation screen: live position, a guide line to the pickup
/// (then the destination) that redraws as the rider moves, other possible
/// routes to choose from, next turn, and the trip buttons.
class DriverTripScreen extends StatefulWidget {
  const DriverTripScreen({super.key, required this.booking});
  final Booking booking;

  @override
  State<DriverTripScreen> createState() => _DriverTripScreenState();
}

class _DriverTripScreenState extends State<DriverTripScreen> {
  late Booking _b = widget.booking;
  LatLng? _me;
  List<RouteInfo> _routes = const [];
  int _pick = 0;
  bool _previewDestination = false;
  DateTime _routedAt = DateTime.fromMillisecondsSinceEpoch(0);
  LatLng? _routedFrom;
  bool _routing = false;
  int _stepIdx = 1;
  int _fitToken = 0;
  List<LatLng> _fit = const [];
  bool _busy = false;
  StreamSubscription<Booking?>? _sub;
  Timer? _clock;

  bool get _pabili => _b.service.name == 'pabili';

  /// What the pickup point is called for this kind of job.
  String get _spot => _pabili ? 'shop' : 'pickup';

  LatLng get _pickup => LatLng(_b.pickupLat, _b.pickupLng);
  LatLng get _dropoff => LatLng(_b.dropoffLat, _b.dropoffLng);
  bool get _ongoing => _b.rawStatus == 'ongoing';
  bool get _ended => _b.rawStatus == 'completed' || _b.rawStatus == 'cancelled';

  /// Pickup before the trip starts, destination after (or when previewed).
  LatLng get _target => _ongoing || _previewDestination ? _dropoff : _pickup;

  RouteInfo? get _route => _routes.isEmpty ? null : _routes[_pick];

  @override
  void initState() {
    super.initState();
    _me = DriverTracker.position.value;
    DriverTracker.position.addListener(_onPosition);
    DriverTracker.start(_b.id);
    if (isOnline) {
      _sub = Tracking.watchBooking(_b.id)
          .listen(_onBooking, onError: (Object _) {});
    }
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _ongoing) setState(() {});
    });
    if (_me != null) _reroute(force: true);
  }

  @override
  void dispose() {
    DriverTracker.position.removeListener(_onPosition);
    _sub?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  void _onBooking(Booking? nb) {
    if (nb == null || !mounted) return;
    final changed = nb.rawStatus != _b.rawStatus;
    setState(() => _b = nb);
    if (changed) {
      _previewDestination = false;
      _reroute(force: true);
    }
    if (_ended) Navigator.maybePop(context);
  }

  void _onPosition() {
    final p = DriverTracker.position.value;
    if (p == null || !mounted) return;
    final first = _me == null;
    setState(() => _me = p);
    _advanceStep(p);
    if (first) {
      _reroute(force: true);
      return;
    }
    // Redraw the guide line when the rider leaves it, or every 30 seconds.
    final r = _route;
    final off = r == null || _distanceToLine(p, r.points) > 70;
    if (off &&
        DateTime.now().difference(_routedAt) > const Duration(seconds: 8)) {
      _reroute(force: true);
    } else if (DateTime.now().difference(_routedAt) >
        const Duration(seconds: 30)) {
      _reroute();
    }
  }

  double _distanceToLine(LatLng p, List<LatLng> line) {
    var best = double.infinity;
    for (final q in line) {
      final d = metersBetween(p.latitude, p.longitude, q.latitude, q.longitude);
      if (d < best) best = d;
    }
    return best;
  }

  void _advanceStep(LatLng p) {
    final steps = _route?.steps ?? const <RouteStep>[];
    while (_stepIdx < steps.length - 1 &&
        metersBetween(
              p.latitude,
              p.longitude,
              steps[_stepIdx].at.latitude,
              steps[_stepIdx].at.longitude,
            ) <
            30) {
      _stepIdx++;
    }
  }

  Future<void> _reroute({bool force = false}) async {
    final me = _me;
    if (me == null || _routing) return;
    _routing = true;
    _routedAt = DateTime.now();
    final target = _target;
    final routes = await findRoutes(me, target);
    _routing = false;
    if (!mounted || target != _target) return;
    setState(() {
      // Keep the same alternative when the list is the same size.
      if (force && _routedFrom == null || _pick >= routes.length) _pick = 0;
      _routes = routes;
      _routedFrom = me;
      _stepIdx = 1;
      if (_fit.isEmpty || force) {
        _fit = [me, target];
        _fitToken++;
      }
    });
  }

  /// Only the part of the guide line still ahead of the rider.
  List<LatLng>? _ahead(RouteInfo? r) {
    final me = _me;
    if (r == null) return null;
    if (me == null) return r.points;
    var idx = 0;
    var best = double.infinity;
    for (var i = 0; i < r.points.length; i++) {
      final q = r.points[i];
      final d = metersBetween(
        me.latitude,
        me.longitude,
        q.latitude,
        q.longitude,
      );
      if (d < best) {
        best = d;
        idx = i;
      }
    }
    return [me, ...r.points.sublist(idx)];
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
      if (isOnline) {
        final fresh = await Bookings.get(_b.id);
        if (mounted) _onBooking(fresh);
      }
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, 'That did not work. Try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _giveUp() async {
    final reason = await askCancelReason(
      context,
      rider: true,
      title: 'Give up this job?',
      message: 'The job goes back to other riders.',
      confirm: 'Give up job',
    );
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await Bookings.cancel(_b.id, reason: reason);
      if (mounted) Navigator.maybePop(context);
      return;
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, 'That did not work. Try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _complete() async {
    await _run(() => Bookings.complete(_b.id));
    if (mounted && _b.rawStatus != 'ongoing') Navigator.maybePop(context);
  }

  Future<void> _openGoogleMaps() async {
    final t = _target;
    final nav = Uri.parse('google.navigation:q=${t.latitude},${t.longitude}');
    if (await canLaunchUrl(nav)) {
      await launchUrl(nav, mode: LaunchMode.externalApplication);
      return;
    }
    await launchUrl(
      Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=${t.latitude},${t.longitude}&travelmode=driving',
      ),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> _chat() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => ChatScreen(
        bookingId: _b.id,
        otherName: _b.customerName,
        asDriver: true,
      ),
    ),
  );

  Widget _banner() {
    final r = _route;
    final me = _me;
    if (me == null) {
      return const Text(
        'Finding your GPS...',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
      );
    }
    final steps = r?.steps ?? const <RouteStep>[];
    if (steps.isEmpty) {
      return Text(
        _ongoing || _previewDestination
            ? 'Head to the destination'
            : 'Head to the $_spot',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      );
    }
    final step = steps[_stepIdx.clamp(0, steps.length - 1)];
    final m = metersBetween(
      me.latitude,
      me.longitude,
      step.at.latitude,
      step.at.longitude,
    );
    final dist = m >= 1000
        ? 'In ${(m / 1000).toStringAsFixed(1)} km'
        : 'In ${(m / 10).round() * 10} m';
    return Row(
      children: [
        const Icon(Icons.turn_right, color: Colors.white, size: 34),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dist,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              Text(
                step.text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _routeChips() {
    if (_routes.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        children: [
          for (var i = 0; i < _routes.length; i++)
            ChoiceChip(
              selected: i == _pick,
              onSelected: (_) => setState(() {
                _pick = i;
                _stepIdx = 1;
              }),
              label: Text(
                '${i == 0 ? 'Fastest' : 'Route ${i + 1}'} · '
                '${_routes[i].km.toStringAsFixed(1)} km · ${_routes[i].etaMinutes} min',
              ),
            ),
        ],
      ),
    );
  }

  Widget _mainButton() {
    final me = _me;
    final away = me == null
        ? null
        : metersBetween(
            me.latitude,
            me.longitude,
            _pickup.latitude,
            _pickup.longitude,
          );
    // Only "arrived" needs the rider to be there. After that was checked, the
    // trip can start even if the rider has already driven off with the
    // passenger or the items.
    final atPickup = _b.rawStatus == 'arrived' || (away != null && away <= 200);
    final farText = away == null
        ? 'Waiting for your GPS...'
        : 'You are ${away < 1000 ? '${away.round()} m' : '${(away / 1000).toStringAsFixed(1)} km'} from the $_spot';
    if (_b.rawStatus == 'accepted' || _b.rawStatus == 'arrived') {
      final arrive = _b.rawStatus == 'accepted';
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton(
            onPressed: _busy || !atPickup
                ? null
                : () => _run(
                    () => Bookings.step(_b.id, arrive ? 'arrived' : 'ongoing'),
                  ),
            child: Text(
              arrive
                  ? (_pabili ? "I'm at the shop" : 'I have arrived')
                  : (_pabili ? 'Items bought, go to customer' : 'Start trip'),
            ),
          ),
          if (!atPickup)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _pabili
                    ? '$farText. Go to the shop first, then the customer.'
                    : '$farText. Go to the pickup first.',
                style: const TextStyle(color: Brand.muted, fontSize: 12),
              ),
            ),
        ],
      );
    }
    return FilledButton(
      onPressed: _busy ? null : _complete,
      child: const Text('Complete trip'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _route;
    final alt = [
      for (var i = 0; i < _routes.length; i++)
        if (i != _pick) _routes[i].points,
    ];
    final label = _ongoing || _previewDestination ? _b.dropoff : _b.pickup;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                RideMap(
                  from: _pickup,
                  to: _dropoff,
                  route: _ahead(r),
                  altRoutes: alt,
                  me: _me,
                  fit: _fit,
                  fitToken: _fitToken,
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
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
                            const SizedBox(width: 10),
                            IconButton.filled(
                              style: IconButton.styleFrom(
                                backgroundColor: Brand.accent,
                                foregroundColor: Colors.white,
                              ),
                              tooltip: 'Safety (SOS)',
                              onPressed: () =>
                                  showSafetyMenu(context, booking: _b),
                              icon: const Icon(Icons.sos),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Brand.deep,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: _banner(),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Brand.deep,
                            ),
                            tooltip: 'Center on me',
                            onPressed: () => setState(() {
                              _fit = [if (_me != null) _me!, _target];
                              _fitToken++;
                            }),
                            icon: const Icon(Icons.my_location),
                          ),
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
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.55,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_ongoing) MeterBar(booking: _b),
                      Row(
                        children: [
                          if (isOnline) ...[
                            PersonPhoto(
                              bookingId: _b.id,
                              who: 'customer',
                              size: 44,
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _b.customerName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                    color: Brand.deep,
                                  ),
                                ),
                                Text(
                                  r == null
                                      ? 'Finding the best way...'
                                      : '${r.km.toStringAsFixed(1)} km · ${r.etaMinutes} min to ${_ongoing || _previewDestination ? 'destination' : 'pickup'}',
                                  style: const TextStyle(color: Brand.muted),
                                ),
                              ],
                            ),
                          ),
                          if (isOnline)
                            IconButton.filledTonal(
                              tooltip: 'Chat',
                              onPressed: _chat,
                              icon: const Icon(Icons.chat_bubble),
                            ),
                          if (_b.customerMobile.isNotEmpty)
                            IconButton.filledTonal(
                              tooltip: 'Call',
                              onPressed: () => launchUrl(
                                Uri.parse('tel:${_b.customerMobile}'),
                              ),
                              icon: const Icon(Icons.call),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      if (!_ongoing)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment(
                                value: false,
                                label: Text('To pickup'),
                                icon: Icon(Icons.trip_origin),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text('To destination'),
                                icon: Icon(Icons.flag),
                              ),
                            ],
                            selected: {_previewDestination},
                            onSelectionChanged: (v) {
                              setState(() {
                                _previewDestination = v.first;
                                _routes = const [];
                                _pick = 0;
                              });
                              _reroute(force: true);
                            },
                          ),
                        ),
                      if (_b.discount > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            'Promo ride: collect ₱${_b.fare}. GelloRide pays you '
                            'the ₱${_b.discount} discount (full price ₱${_b.fare + _b.discount}).',
                            style: const TextStyle(
                              color: Brand.deep,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      _routeChips(),
                      Row(
                        children: [
                          Expanded(child: _mainButton()),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: _openGoogleMaps,
                            icon: const Icon(Icons.navigation),
                            label: const Text('Google Maps'),
                          ),
                        ],
                      ),
                      if (!_ongoing && isOnline)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _busy ? null : _giveUp,
                            child: const Text('Give up this job'),
                          ),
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
