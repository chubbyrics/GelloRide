import '../core/fare.dart';
import 'api.dart';
import 'auth.dart';
import 'geo.dart';

/// The price comes from the server, so every phone shows the same number the
/// booking will actually cost, even if the app on the phone is an older build.
class Fares {
  /// The server's price, or null when offline or the server cannot be reached
  /// (the caller then falls back to the rates built into the app).
  static Future<int?> estimate({
    required Service service,
    required double km,
    required Place from,
    required Place to,
    int stores = 1,
  }) async {
    if (!isOnline) return null;
    try {
      Map<String, Object> pt(Place p) => {
        'label': p.name,
        'lat': p.point.latitude,
        'lng': p.point.longitude,
      };
      final r = await Api.call(
        'POST',
        '/fare/estimate',
        body: {
          'service': service.name,
          'km': km,
          'stores': stores,
          'pickup': pt(from),
          'drop': pt(to),
        },
      ) as Map;
      return (r['fare'] as num).toInt();
    } catch (_) {
      return null;
    }
  }
}
