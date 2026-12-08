import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../core/fare.dart';
import '../core/message.dart';
import '../core/theme.dart';
import '../services/geo.dart';
import 'meter_screen.dart';

class BookingScreen extends StatefulWidget {
  const BookingScreen({super.key, required this.service});
  final Service service;

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  static const _maasin = LatLng(10.1335, 124.8449);

  final _map = MapController();
  final _name = TextEditingController();
  final _details = TextEditingController();

  /// Index 0 is the starting point, 1 is the destination.
  final List<Place?> _places = [null, null];
  int _active = 0;
  RouteInfo? _route;
  bool _busy = false;
  int _request = 0;

  @override
  void dispose() {
    _map.dispose();
    _name.dispose();
    _details.dispose();
    super.dispose();
  }

  String _title(int i) {
    final buying = widget.service == Service.pabili;
    if (i == 0) return buying ? 'Where to buy' : 'Starting point';
    return buying ? 'Deliver to' : 'Destination';
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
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
      _map.move(place.point, 15);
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
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(route.points),
        padding: const EdgeInsets.all(40),
        maxZoom: 16,
      ),
    );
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

  String _pin(LatLng p) =>
      'https://maps.google.com/?q='
      '${p.latitude.toStringAsFixed(6)},${p.longitude.toStringAsFixed(6)}';

  String? _message() {
    final from = _places[0], to = _places[1], route = _route;
    if (from == null || to == null || route == null) return null;
    return bookingMessage(
      service: widget.service,
      name: _name.text.trim(),
      pickup: from.name,
      pickupPin: _pin(from.point),
      dropoff: to.name,
      dropoffPin: _pin(to.point),
      details: _details.text.trim(),
      km: route.km,
      fare: rates[widget.service]!.fare(route.km),
    );
  }

  Future<void> _send(Uri? uri, String message) async {
    await Clipboard.setData(ClipboardData(text: message));
    if (uri == null) {
      return _say('Booking copied. Paste it in your chat with GelloRide.');
    }
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return _say('Booking copied. Paste it if the message is empty.');
      }
    } catch (_) {}
    _say('Could not open the app. Your booking is copied.');
  }

  Widget _placeTile(int i) {
    final selected = _active == i;
    return Card(
      color: selected ? Brand.mint : Colors.white,
      child: ListTile(
        leading: Icon(
          i == 0 ? Icons.trip_origin : Icons.location_on,
          color: i == 0 ? Brand.navy : Brand.terracotta,
        ),
        title: Text(
          _title(i),
          style: const TextStyle(fontSize: 12, color: Brand.slate),
        ),
        subtitle: Text(
          _places[i]?.name ?? 'Tap the map or search',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => setState(() => _active = i),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Search',
              onPressed: () => _search(i),
              icon: const Icon(Icons.search),
            ),
            IconButton(
              tooltip: 'Use my location',
              onPressed: () => _useMyLocation(i),
              icon: const Icon(Icons.my_location),
            ),
          ],
        ),
      ),
    );
  }

  Marker _marker(int i) => Marker(
    point: _places[i]!.point,
    width: 40,
    height: 40,
    alignment: Alignment.topCenter,
    child: Icon(
      Icons.location_on,
      size: 40,
      color: i == 0 ? Brand.navy : Brand.terracotta,
    ),
  );

  Widget _estimate() {
    final route = _route;
    final rate = rates[widget.service]!;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Brand.navy,
        borderRadius: BorderRadius.circular(16),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: _busy
            ? const Text('Computing fare...')
            : route == null
            ? const Text('Set both points to see your fare.')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Estimated fare'),
                  Text(
                    '₱${rate.fare(route.km)}',
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${route.km.toStringAsFixed(1)} km'
                    '${route.isRough ? ' (rough guess, route server unavailable)' : ' by road'}',
                  ),
                  if (widget.service == Service.pabili)
                    const Text('Cost of items is not included.'),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detailsHint = switch (widget.service) {
      Service.sakay => 'Notes for the rider (optional)',
      Service.pabili => 'What should we buy?',
      Service.padala => 'Item, receiver name and number',
    };
    final ready =
        _route != null &&
        (widget.service == Service.sakay || _details.text.trim().isNotEmpty);

    return Scaffold(
      appBar: AppBar(title: Text('${widget.service.label} booking')),
      body: Column(
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.3,
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _maasin,
                initialZoom: 13,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onTap: (_, point) =>
                    _setPlace(_active, Place('Pinned on map', point)),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'ph.gelloride.gelloride',
                ),
                if (_route != null)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _route!.points,
                        strokeWidth: 5,
                        color: Brand.terracotta,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    for (var i = 0; i < 2; i++)
                      if (_places[i] != null) _marker(i),
                  ],
                ),
                const SimpleAttributionWidget(
                  source: Text('OpenStreetMap contributors'),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _placeTile(0),
                  _placeTile(1),
                  const SizedBox(height: 8),
                  _estimate(),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Your name'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _details,
                    minLines: 2,
                    maxLines: 5,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: detailsHint),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: ready
                        ? () => _send(
                            messengerPage.isEmpty
                                ? null
                                : Uri.https('m.me', '/$messengerPage'),
                            _message()!,
                          )
                        : null,
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Book via Messenger'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: ready
                        ? () => _send(
                            Uri.parse(
                              'sms:$bookingNumber?body='
                              '${Uri.encodeComponent(_message()!)}',
                            ),
                            _message()!,
                          )
                        : null,
                    icon: const Icon(Icons.sms_outlined),
                    label: const Text('Book via text'),
                  ),
                  TextButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => MeterScreen(service: widget.service),
                      ),
                    ),
                    icon: const Icon(Icons.speed),
                    label: const Text('Open fare meter'),
                  ),
                ],
              ),
            ),
          ),
        ],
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
