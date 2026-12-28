import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../core/theme.dart';
import '../services/geo.dart';
import '../services/places.dart';
import '../widgets/ride_map.dart';
import 'auth_gate.dart';

/// Lets the customer choose a place: GelloRide's own places first, recent
/// destinations, the phone's GPS, a search on the map service, or a pin.
Future<Place?> pickPlace(
  BuildContext context, {
  required String title,
  LatLng? near,
}) => showModalBottomSheet<Place>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _PlaceSheet(title: title, near: near),
);

class _PlaceSheet extends StatefulWidget {
  const _PlaceSheet({required this.title, this.near});
  final String title;
  final LatLng? near;

  @override
  State<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<_PlaceSheet> {
  final _text = TextEditingController();
  Timer? _debounce;
  List<Place> _saved = [];
  List<Place> _recent = [];
  List<Place> _map = [];
  String _status = '';
  bool _busy = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _loadOwn('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  /// Our own server: quick, so it can answer while the person types.
  Future<void> _loadOwn(String q) async {
    final request = ++_request;
    try {
      final r = await PlacesApi.search(q, near: widget.near);
      if (!mounted || request != _request) return;
      setState(() {
        _saved = r.saved;
        _recent = r.recent;
      });
    } catch (_) {}
  }

  void _typed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (q.trim().isEmpty) setState(() => _map = []);
      _loadOwn(q);
      _suggest(q.trim());
    });
  }

  /// Places from the map that appear while the person is still typing.
  Future<void> _suggest(String q) async {
    if (useGoogleMaps || q.length < 3) return;
    try {
      final results = await suggestPlaces(q, near: widget.near);
      if (!mounted || q != _text.text.trim()) return;
      setState(() {
        _map = results;
        _status = '';
      });
    } catch (_) {}
  }

  /// The map service asks us to search only when the person presses search.
  Future<void> _searchMap() async {
    final q = _text.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _busy = true;
      _status = 'Searching the map...';
    });
    try {
      final results = await searchPlaces(q, near: widget.near);
      if (!mounted) return;
      setState(() {
        _map = results;
        _busy = false;
        _status = results.isEmpty
            ? 'Nothing found. Try "Choose on map" instead.'
            : '';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = 'Search failed. Check your internet.';
        });
      }
    }
  }

  Future<void> _useGps() async {
    setState(() {
      _busy = true;
      _status = 'Finding you...';
    });
    final place = await myLocationPlace();
    if (!mounted) return;
    if (place == null) {
      setState(() {
        _busy = false;
        _status =
            'Could not get your location. Turn on GPS and allow location.';
      });
      return;
    }
    Navigator.pop(context, place);
  }

  Future<void> _onMap() async {
    final place = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => MapPinScreen(start: widget.near)),
    );
    if (place != null && mounted) Navigator.pop(context, place);
  }

  Widget _header(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
    child: Text(
      label,
      style: const TextStyle(
        fontWeight: FontWeight.w800,
        color: Brand.muted,
        fontSize: 12,
      ),
    ),
  );

  Widget _tile(Place p, IconData icon) => ListTile(
    leading: Icon(icon, color: Brand.blue),
    title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: p.note.isEmpty ? null : Text(p.note),
    onTap: () => Navigator.pop(context, p),
  );

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final q = _text.text.trim();
    return SizedBox(
      height: height * 0.9,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: TextField(
                controller: _text,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _typed,
                onSubmitted: (_) => _searchMap(),
                decoration: InputDecoration(
                  labelText: widget.title,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: q.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _text.clear();
                            _typed('');
                            setState(() {});
                          },
                        ),
                ),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                children: [
                  ListTile(
                    leading: const Icon(Icons.my_location, color: Brand.blue),
                    title: const Text('Use my current location'),
                    onTap: _busy ? null : _useGps,
                  ),
                  ListTile(
                    leading: const Icon(Icons.push_pin, color: Brand.blue),
                    title: const Text('Choose on map'),
                    subtitle: const Text('Move the map to the exact spot'),
                    onTap: _onMap,
                  ),
                  if (q.isNotEmpty)
                    ListTile(
                      leading: const Icon(
                        Icons.travel_explore,
                        color: Brand.accent,
                      ),
                      title: Text('Search the map for "$q"'),
                      onTap: _busy ? null : _searchMap,
                    ),
                  if (_status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _status,
                        style: const TextStyle(color: Brand.muted),
                      ),
                    ),
                  if (_saved.isNotEmpty) _header('PLACES IN SOUTHERN LEYTE'),
                  for (final p in _saved) _tile(p, Icons.place),
                  if (_recent.isNotEmpty) _header('RECENT'),
                  for (final p in _recent) _tile(p, Icons.history),
                  if (_map.isNotEmpty) _header('FROM THE MAP'),
                  for (final p in _map) _tile(p, Icons.place_outlined),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Move the map under a fixed pin, like Grab and Move It. Returns the place.
class MapPinScreen extends StatefulWidget {
  const MapPinScreen({super.key, this.start});
  final LatLng? start;

  @override
  State<MapPinScreen> createState() => _MapPinScreenState();
}

class _MapPinScreenState extends State<MapPinScreen> {
  late LatLng _center = widget.start ?? defaultCenter;
  LatLng? _me;
  String? _name;
  Timer? _timer;
  int _request = 0;
  int _fitToken = 0;
  List<LatLng> _fit = const [];

  @override
  void initState() {
    super.initState();
    if (widget.start == null) _goToMe();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _goToMe() async {
    final p = await currentPoint();
    if (!mounted) return;
    if (p == null) {
      toast(context, 'Could not get your location. Turn on GPS.');
      return;
    }
    setState(() {
      _me = p;
      _center = p;
      _fit = [p];
      _fitToken++;
    });
    _resolveSoon();
  }

  void _moved(LatLng c) {
    _center = c;
    if (_name != null && mounted) setState(() => _name = null);
    _resolveSoon();
  }

  void _resolveSoon() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 700), () async {
      final request = ++_request;
      final name = await reverseName(_center);
      if (mounted && request == _request) setState(() => _name = name);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        RideMap(
          from: null,
          to: null,
          route: null,
          initialCenter: _center,
          me: _me,
          fit: _fit,
          fitToken: _fitToken,
          onCenterChanged: _moved,
        ),
        // The pin stays in the middle; its tip points at the map's center.
        const IgnorePointer(
          child: Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: 48),
              child: Icon(Icons.location_on, size: 48, color: Brand.accent),
            ),
          ),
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
                    backgroundColor: Colors.white,
                    foregroundColor: Brand.deep,
                  ),
                  tooltip: 'My location',
                  onPressed: _goToMe,
                  icon: const Icon(Icons.my_location),
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: Colors.white,
            elevation: 12,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _name ?? 'Finding the address...',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Brand.deep,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => Navigator.pop(
                        context,
                        Place(_name ?? 'Pinned location', _center, kind: 'pin'),
                      ),
                      child: const Text('Confirm this spot'),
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
