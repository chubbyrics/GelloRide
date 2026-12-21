import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/booking.dart';
import 'api.dart';
import 'auth.dart';
import 'geo.dart';

class DriverFix {
  const DriverFix(
    this.point,
    this.time, {
    this.distanceKm,
    this.etaMinutes,
    this.toDropoff = false,
  });
  final LatLng point;
  final DateTime? time;

  /// Worked out by the server: road distance and minutes to the pickup point,
  /// or to the destination once the trip has started.
  final double? distanceKm;
  final int? etaMinutes;
  final bool toDropoff;
}

/// "Arriving in about 5 min" style text.
String etaText(int minutes) =>
    minutes <= 1 ? 'Arriving in about 1 min' : 'Arriving in about $minutes min';

/// "just now", "2 min ago" for the rider's last GPS update.
String agoText(Duration age) {
  if (age.inSeconds < 45) return 'just now';
  if (age.inMinutes < 60) return '${age.inMinutes} min ago';
  return 'over an hour ago';
}

class Tracking {
  /// Asks the server again and again until the screen stops listening.
  static Stream<T> _poll<T extends Object>(
    Future<T?> Function() fetch,
    Duration every,
  ) {
    late final StreamController<T> controller;
    Timer? timer;
    var busy = false;
    Future<void> tick() async {
      if (busy || controller.isClosed) return;
      busy = true;
      try {
        final value = await fetch();
        if (value != null && !controller.isClosed) controller.add(value);
      } catch (_) {
        // Try again on the next round.
      }
      busy = false;
    }

    controller = StreamController<T>(
      onListen: () {
        tick();
        timer = Timer.periodic(every, (_) => tick());
      },
      onCancel: () => timer?.cancel(),
    );
    return controller.stream;
  }

  /// The rider's latest position; nothing until the first GPS update arrives.
  static Stream<DriverFix?> watchDriver(String bookingId) => _poll<DriverFix>(
    () async {
      final j =
          await Api.call('GET', '/bookings/$bookingId/driver-location') as Map;
      if (j['lat'] == null || j['lng'] == null) return null;
      return DriverFix(
        LatLng((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble()),
        DateTime.tryParse((j['at'] as String?) ?? '')?.toLocal(),
        distanceKm: (j['distanceKm'] as num?)?.toDouble(),
        etaMinutes: (j['etaMinutes'] as num?)?.toInt(),
        toDropoff: j['phase'] == 'dropoff',
      );
    },
    const Duration(seconds: 6),
  );

  /// The whole booking, refreshed every few seconds (status, rider, changes, chat).
  static Stream<Booking?> watchBooking(String bookingId) => _poll<Booking>(
    () async => Booking.fromApi(
      Map<String, dynamic>.from(
        await Api.call('GET', '/bookings/$bookingId') as Map,
      ),
    ),
    const Duration(seconds: 5),
  );
}

/// Sends the driver's GPS position while they have an accepted booking.
class DriverTracker {
  static const _every = Duration(seconds: 8);

  /// Booking being shared right now, or null.
  static final active = ValueNotifier<String?>(null);

  /// The rider's latest GPS position, for the navigation screen.
  static final position = ValueNotifier<LatLng?>(null);

  static StreamSubscription<Position>? _sub;
  static DateTime _lastWrite = DateTime.fromMillisecondsSinceEpoch(0);

  static LocationSettings get _settings {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        intervalDuration: const Duration(seconds: 5),
        // Keeps sharing while the screen is off.
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'GelloRide: sharing your location',
          notificationText: 'The customer can see where you are',
          enableWakeLock: true,
        ),
      );
    }
    return AppleSettings(
      accuracy: LocationAccuracy.high,
      allowBackgroundLocationUpdates: true,
      showBackgroundLocationIndicator: true,
    );
  }

  /// Returns a message to show if location could not be started.
  static Future<String?> start(String bookingId) async {
    if (!isOnline || active.value == bookingId) return null;
    await stop();
    final problem = await locationProblem();
    if (problem != null) return problem;
    active.value = bookingId;
    _sub = Geolocator.getPositionStream(locationSettings: _settings)
        .listen((p) {
          // A weak GPS fix (indoors, under cover) would draw the rider in the wrong place.
          if (p.accuracy > 100) return;
          position.value = LatLng(p.latitude, p.longitude);
          final now = DateTime.now();
          if (now.difference(_lastWrite) < _every) return;
          _lastWrite = now;
          unawaited(
            Api.call(
              'PUT',
              '/driver/location',
              body: {'lat': p.latitude, 'lng': p.longitude},
            ).then((_) {}, onError: (Object _) {}),
          );
        }, onError: (Object _) {});
    return null;
  }

  static Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    active.value = null;
  }
}
