import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'auth.dart';
import 'geo.dart';

/// GelloRide's own places (added by the admin) and the customer's recent destinations.
class PlacesApi {
  static Future<({List<Place> saved, List<Place> recent})> search(
    String query, {
    LatLng? near,
  }) async {
    if (!isOnline) return (saved: <Place>[], recent: <Place>[]);
    final q = Uri(
      queryParameters: {
        if (query.trim().isNotEmpty) 'q': query.trim(),
        if (near != null) 'lat': '${near.latitude}',
        if (near != null) 'lng': '${near.longitude}',
      },
    ).query;
    final j = await Api.call('GET', '/places?$q') as Map;
    Place read(Map m, String kind) => Place(
      m['name'] as String,
      LatLng((m['lat'] as num).toDouble(), (m['lng'] as num).toDouble()),
      kind: kind,
      note: [
        if (m['address'] is String && (m['address'] as String).isNotEmpty)
          m['address'] as String,
        if (m['km'] is num) '${(m['km'] as num).toStringAsFixed(1)} km away',
      ].join(' · '),
    );
    return (
      saved: [for (final m in j['places'] as List) read(m as Map, 'saved')],
      recent: [for (final m in j['recent'] as List) read(m as Map, 'recent')],
    );
  }
}
