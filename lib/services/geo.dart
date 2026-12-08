// Free OpenStreetMap services: fine for testing, not for heavy public use.
import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../core/meter.dart';

const _headers = {'User-Agent': 'GelloRide/0.1 (ph.gelloride.gelloride)'};
const _timeout = Duration(seconds: 12);

class Place {
  const Place(this.name, this.point);
  final String name;
  final LatLng point;
}

class RouteInfo {
  const RouteInfo(this.km, this.points, {required this.isRough});
  final double km;
  final List<LatLng> points;
  final bool isRough;
}

Future<List<Place>> searchPlaces(String query) async {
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
    final uri = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
      '?overview=full&geometries=geojson',
    );
    final res = await http.get(uri, headers: _headers).timeout(_timeout);
    final route = (jsonDecode(res.body)['routes'] as List).first;
    return RouteInfo((route['distance'] as num) / 1000, [
      for (final c in route['geometry']['coordinates'] as List)
        LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
    ], isRough: false);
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
