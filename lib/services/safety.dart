import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'auth.dart';

/// Version sent with error reports. Keep in step with pubspec.yaml.
const appVersion = '0.11.0';

/// Emergency alert, trip sharing, problem reports, account deletion and
/// error reports. All of these talk to the server, so they need a connection.
class Safety {
  static Future<Position?> _here() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } catch (_) {
      try {
        return await Geolocator.getLastKnownPosition();
      } catch (_) {
        return null;
      }
    }
  }

  /// Sends an SOS with the phone's GPS position. The admin sees it at once.
  static Future<void> sos({String? bookingId}) async {
    final p = await _here();
    await Api.call(
      'POST',
      '/sos',
      body: {
        if (bookingId != null) 'bookingId': bookingId,
        if (p != null) 'lat': p.latitude,
        if (p != null) 'lng': p.longitude,
      },
    );
  }

  /// Makes (or reuses) a live link and opens the phone's share sheet.
  static Future<void> shareTrip(String bookingId) async {
    final r = await Api.call('POST', '/bookings/$bookingId/share') as Map;
    await Share.share(
      'Follow my GelloRide trip live: ${r['url']}',
      subject: 'My GelloRide trip',
    );
  }

  static Future<void> report(String bookingId, String kind, String message) =>
      Api.call(
        'POST',
        '/bookings/$bookingId/report',
        body: {'kind': kind, 'message': message.trim()},
      );

  /// Deletes the account and all personal data on the server.
  static Future<void> deleteAccount(String password) async {
    await Api.call(
      'DELETE',
      '/me',
      body: {'confirm': 'DELETE', 'password': password},
    );
    await Auth.logout();
  }

  /// Sends an app error to the server so it shows in the admin website.
  static void reportError(Object error, StackTrace? stack) {
    if (!isOnline) return;
    Api.call(
      'POST',
      '/diagnostics',
      body: {
        'message': '$error',
        'stack': '$stack',
        'platform': defaultTargetPlatform.name,
        'version': appVersion,
      },
    ).then((_) {}, onError: (Object _) {});
  }
}
