// Google services when a key is built in, otherwise free OpenStreetMap
// services (fine for testing, not for heavy public use).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../core/meter.dart';

const _headers = {'User-Agent': 'GelloRide/0.1 (ph.gelloride.gelloride)'};
const _timeout = Duration(seconds: 12);
const _googleKey = String.fromEnvironment('MAPS_API_KEY');

/// iOS still needs its own Google Maps setup, so it uses OpenStreetMap.
bool get useGoogleMaps =>
    _googleKey != '' && defaultTargetPlatform == TargetPlatform.android;

Future<Map<String, dynamic>> _google(
  String url,
  String fields,
  Map<String, Object> body,
) async {
  final res = await http
      .post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'X-Goog-Api-Key': _googleKey,
          'X-Goog-FieldMask': fields,
        },
        body: jsonEncode(body),
      )
      .timeout(_timeout);
  if (res.statusCode != 200) throw Exception('Google ${res.statusCode}');
  return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
}

Map<String, double> _latLng(LatLng p) => {
  'latitude': p.latitude,
  'longitude': p.longitude,
};

List<LatLng> _line(List<dynamic> coordinates) => [
  for (final c in coordinates)
    LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
];

Future<List<Place>> _googleSearch(String query) async {
  final data = await _google(
    'https://places.googleapis.com/v1/places:searchText',
    'places.displayName,places.formattedAddress,places.location',
    {
      'textQuery': query,
      'regionCode': 'PH',
      'pageSize': 6,
      'locationBias': {
        'rectangle': {
          'low': _latLng(const LatLng(9.9, 124.7)),
          'high': _latLng(const LatLng(10.65, 125.4)),
        },
      },
    },
  );
  return [
    for (final p in (data['places'] ?? []) as List)
      Place(
        '${p['displayName']['text']}, ${p['formattedAddress']}',
        LatLng(
          (p['location']['latitude'] as num).toDouble(),
          (p['location']['longitude'] as num).toDouble(),
        ),
      ),
  ];
}

/// Google sends durations as text such as "312s"; returns minutes.
double? _minutes(Object? text) {
  final s = double.tryParse('$text'.replaceAll('s', ''));
  return s == null ? null : s / 60;
}

Future<RouteInfo> _googleRoute(LatLng from, LatLng to) async {
  final data = await _google(
    'https://routes.googleapis.com/directions/v2:computeRoutes',
    'routes.distanceMeters,routes.duration,routes.polyline.geoJsonLinestring',
    {
      'origin': {
        'location': {'latLng': _latLng(from)},
      },
      'destination': {
        'location': {'latLng': _latLng(to)},
      },
      'travelMode': 'DRIVE',
      'polylineEncoding': 'GEO_JSON_LINESTRING',
    },
  );
  final route = (data['routes'] as List).first;
  return RouteInfo(
    (route['distanceMeters'] as num) / 1000,
    _line(route['polyline']['geoJsonLinestring']['coordinates'] as List),
    isRough: false,
    minutes: _minutes(route['duration']),
  );
}

class Place {
  const Place(this.name, this.point);
  final String name;
  final LatLng point;
}

class RouteInfo {
  const RouteInfo(this.km, this.points, {required this.isRough, this.minutes});
  final double km;
  final List<LatLng> points;
  final bool isRough;

  /// Driving time from the route server, when it gave one.
  final double? minutes;

  /// Server time, or a guess at motorcycle speed in town.
  int get etaMinutes => (minutes ?? roughMinutes(km)).ceil().clamp(1, 999);
}

/// About 25 km/h average in town.
double roughMinutes(double km) => km / 25 * 60;

Future<List<Place>> searchPlaces(String query) async {
  if (useGoogleMaps) return _googleSearch(query);
  final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
    'q': query,
    'format': 'jsonv2',
    'limit': '6',
    'countrycodes': 'ph',
    'viewbox': '124.7,10.65,125.4,9.9', // prefer Southern Leyte
  });
  final res = await http.get(uri, headers: _headers).timeout(_timeout);
  if (res.statusCode != 200) throw Exception('Search failed');
  return [
    for (final r in jsonDecode(res.body) as List)
      Place(
        r['display_name'] as String,
        LatLng(
          double.parse(r['lat'] as String),
          double.parse(r['lon'] as String),
        ),
      ),
  ];
}

/// Road route. Falls back to a rough straight-line guess if the server fails.
Future<RouteInfo> findRoute(LatLng from, LatLng to) async {
  try {
    if (useGoogleMaps) return await _googleRoute(from, to);
    final uri = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
      '?overview=full&geometries=geojson',
    );
    final res = await http.get(uri, headers: _headers).timeout(_timeout);
    final route = (jsonDecode(res.body)['routes'] as List).first;
    return RouteInfo(
      (route['distance'] as num) / 1000,
      [
        for (final c in route['geometry']['coordinates'] as List)
          LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
      ],
      isRough: false,
      minutes: (route['duration'] as num) / 60,
    );
  } catch (_) {
    final straight = metersBetween(
      from.latitude,
      from.longitude,
      to.latitude,
      to.longitude,
    );
    return RouteInfo(straight * 1.3 / 1000, [from, to], isRough: true);
  }
}

/// Returns null when ready, or a message telling the user what to fix.
Future<String?> locationProblem() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    return 'Please turn on Location (GPS).';
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    return 'Please allow location access for GelloRide in your settings.';
  }
  return null;
}
