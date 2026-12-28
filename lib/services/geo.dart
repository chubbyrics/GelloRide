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

Future<List<Place>> _googleSearch(String query, LatLng? near) async {
  final data = await _google(
    'https://places.googleapis.com/v1/places:searchText',
    'places.displayName,places.formattedAddress,places.location',
    {
      'textQuery': query,
      'regionCode': 'PH',
      'pageSize': 6,
      'locationBias': near != null
          ? {
              'circle': {'center': _latLng(near), 'radius': 30000.0},
            }
          : {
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
  const Place(this.name, this.point, {this.kind = 'map', this.note = ''});
  final String name;
  final LatLng point;

  /// Where it came from: saved (our list), recent, map (search), gps or pin.
  final String kind;

  /// A short second line, such as the barangay or the distance.
  final String note;
}

/// One turn on a route, like "Turn left onto Rizal Street".
class RouteStep {
  const RouteStep(this.text, this.meters, this.at);
  final String text;
  final double meters;
  final LatLng at;
}

class RouteInfo {
  const RouteInfo(
    this.km,
    this.points, {
    required this.isRough,
    this.minutes,
    this.steps = const [],
  });
  final List<RouteStep> steps;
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

/// Search on the map service. [near] (the customer's GPS) puts nearby places first.
Future<List<Place>> searchPlaces(String query, {LatLng? near}) async {
  if (useGoogleMaps) return _googleSearch(query, near);
  final c = near ?? const LatLng(10.28, 125.05); // middle of Southern Leyte
  final span = near != null ? 0.35 : 0.65;
  final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
    'q': query,
    'format': 'jsonv2',
    'limit': '8',
    'countrycodes': 'ph',
    'addressdetails': '1',
    'viewbox':
        '${c.longitude - span},${c.latitude + span},${c.longitude + span},${c.latitude - span}',
  });
  final res = await http.get(uri, headers: _headers).timeout(_timeout);
  if (res.statusCode != 200) throw Exception('Search failed');
  return [
    for (final r in jsonDecode(res.body) as List)
      Place(
        _shortName(r as Map<String, dynamic>),
        LatLng(
          double.parse(r['lat'] as String),
          double.parse(r['lon'] as String),
        ),
        note: _area(r['address']),
      ),
  ];
}

/// Suggestions while typing (Photon, built on OpenStreetMap), inside and
/// around Southern Leyte. Finds barangays, shops and other places.
Future<List<Place>> suggestPlaces(String query, {LatLng? near}) async {
  final uri = Uri.https('photon.komoot.io', '/api/', {
    'q': query,
    'limit': '8',
    'bbox': '124.6,9.85,125.45,10.75',
    if (near != null) 'lat': '${near.latitude}',
    if (near != null) 'lon': '${near.longitude}',
  });
  final res = await http.get(uri, headers: _headers).timeout(_timeout);
  if (res.statusCode != 200) throw Exception('Search failed');
  final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  final out = <Place>[];
  for (final f in data['features'] as List) {
    final p = (f as Map)['properties'] as Map;
    final at = f['geometry']['coordinates'] as List;
    final name = (p['name'] ?? p['street']) as String?;
    if (name == null) continue;
    final area = <String>{
      for (final k in const [
        'street',
        'locality',
        'district',
        'city',
        'county',
      ])
        if (p[k] is String && p[k] != name) p[k] as String,
    };
    out.add(
      Place(
        name,
        LatLng((at[1] as num).toDouble(), (at[0] as num).toDouble()),
        note: area.take(3).join(', '),
      ),
    );
  }
  return out;
}

String _area(Object? address) {
  if (address is! Map) return '';
  final parts = <String>[];
  for (final k in const [
    'suburb',
    'neighbourhood',
    'village',
    'hamlet',
    'city_district',
    'city',
    'town',
    'municipality',
    'county',
  ]) {
    final v = address[k];
    if (v is String && v.isNotEmpty && !parts.contains(v)) parts.add(v);
    if (parts.length == 2) break;
  }
  return parts.join(', ');
}

/// "Maasin City Hall" instead of the long address Nominatim sends back.
String _shortName(Map<String, dynamic> r) {
  final name = r['name'];
  if (name is String && name.isNotEmpty) return name;
  final address = r['address'];
  if (address is Map) {
    final road = address['road'] ?? address['pedestrian'] ?? address['path'];
    final area = _area(address);
    if (road is String && road.isNotEmpty) {
      return area.isEmpty ? road : '$road, $area';
    }
    if (area.isNotEmpty) return area;
  }
  return (r['display_name'] as String).split(',').take(3).join(',').trim();
}

/// A readable name for a spot picked on the map or by GPS.
Future<String> reverseName(LatLng p) async {
  try {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': '${p.latitude}',
      'lon': '${p.longitude}',
      'zoom': '18',
      'addressdetails': '1',
    });
    final res = await http.get(uri, headers: _headers).timeout(_timeout);
    if (res.statusCode == 200) {
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      if (j['error'] == null) return _shortName(j);
    }
  } catch (_) {}
  return 'Pinned location';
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

String _stepText(Map step) {
  final m = (step['maneuver'] as Map?) ?? const {};
  final type = '${m['type']}';
  final mod = '${m['modifier'] ?? ''}';
  final name = (step['name'] as String?) ?? '';
  final onto = name.isEmpty ? '' : ' onto $name';
  if (type == 'arrive') return 'You have arrived';
  if (type == 'depart') return 'Head out${name.isEmpty ? '' : ' on $name'}';
  if (type == 'roundabout' || type == 'rotary') {
    return 'Take the roundabout$onto';
  }
  if (mod == 'uturn') return 'Make a U-turn';
  if (mod == 'straight' || type == 'continue') {
    return 'Continue straight${name.isEmpty ? '' : ' on $name'}';
  }
  if (mod.isEmpty) return 'Continue$onto';
  return 'Turn ${mod.replaceAll('slight ', 'slightly ')}$onto';
}

/// Up to three road routes (fastest first) with turn-by-turn steps.
/// Falls back to one route when the map service cannot give more.
Future<List<RouteInfo>> findRoutes(LatLng from, LatLng to) async {
  if (!useGoogleMaps) {
    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
        '?overview=full&geometries=geojson&alternatives=true&steps=true',
      );
      final res = await http.get(uri, headers: _headers).timeout(_timeout);
      final routes = (jsonDecode(res.body)['routes'] as List).take(3);
      return [
        for (final r in routes)
          RouteInfo(
            (r['distance'] as num) / 1000,
            [
              for (final c in r['geometry']['coordinates'] as List)
                LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
            ],
            isRough: false,
            minutes: (r['duration'] as num) / 60,
            steps: [
              for (final leg in r['legs'] as List)
                for (final st in leg['steps'] as List)
                  RouteStep(
                    _stepText(st as Map),
                    (st['distance'] as num).toDouble(),
                    LatLng(
                      ((st['maneuver']['location'] as List)[1] as num)
                          .toDouble(),
                      ((st['maneuver']['location'] as List)[0] as num)
                          .toDouble(),
                    ),
                  ),
            ],
          ),
      ];
    } catch (_) {}
  }
  return [await findRoute(from, to)];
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

/// Middle of Maasin City, where the map starts when nothing else is known.
const defaultCenter = LatLng(10.1335, 124.8449);

/// The phone's GPS position, or null when it cannot be read (no permission,
/// GPS off, no signal). Falls back to the last position the phone knew.
Future<LatLng?> currentPoint({
  Duration limit = const Duration(seconds: 15),
}) async {
  if (await locationProblem() != null) return null;
  try {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: limit,
      ),
    );
    return LatLng(p.latitude, p.longitude);
  } catch (_) {
    try {
      final last = await Geolocator.getLastKnownPosition();
      return last == null ? null : LatLng(last.latitude, last.longitude);
    } catch (_) {
      return null;
    }
  }
}

/// The phone's position as a named place ("Purok 3, Tunga-tunga, Maasin").
Future<Place?> myLocationPlace() async {
  final point = await currentPoint();
  if (point == null) return null;
  final name = await reverseName(point);
  return Place(
    name == 'Pinned location' ? 'My current location' : name,
    point,
    kind: 'gps',
    note: 'My current location',
  );
}
