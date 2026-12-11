import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/booking.dart';
import 'auth.dart';
import 'geo.dart';

class DriverFix {
  const DriverFix(this.point, this.time);
  final LatLng point;
  final DateTime? time;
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
  static DocumentReference<Map<String, dynamic>> _location(String bookingId) =>
      FirebaseFirestore.instance.collection('driver_locations').doc(bookingId);

  /// The rider's latest position; null until the first GPS update arrives.
  static Stream<DriverFix?> watchDriver(String bookingId) =>
      _location(bookingId).snapshots().map((snap) {
        final d = snap.data();
        if (d == null) return null;
        final stamp = d['updated_at'];
        return DriverFix(
          LatLng((d['lat'] as num).toDouble(), (d['lng'] as num).toDouble()),
          stamp is Timestamp ? stamp.toDate() : DateTime.now(),
        );
      });

  static Stream<BookingStatus?> watchStatus(String bookingId) =>
      FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .snapshots()
          .map((snap) {
            final s = snap.data()?['status'];
            return s == null ? null : BookingStatus.values.byName(s as String);
          });
}

/// Sends the driver's GPS position while they have an accepted booking.
class DriverTracker {
  static const _every = Duration(seconds: 8);

  /// Booking being shared right now, or null.
  static final active = ValueNotifier<String?>(null);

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
    final uid = firebaseAuth.currentUser?.uid;
    if (uid == null) return null;
    active.value = bookingId;
    _sub = Geolocator.getPositionStream(locationSettings: _settings)
        .listen((p) {
          final now = DateTime.now();
          if (now.difference(_lastWrite) < _every) return;
          _lastWrite = now;
          Tracking._location(bookingId)
              .set({
                'driver_id': uid,
                'lat': p.latitude,
                'lng': p.longitude,
                'updated_at': FieldValue.serverTimestamp(),
              })
              .catchError((Object _) {});
        }, onError: (Object _) {});
    return null;
  }

  static Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    active.value = null;
  }
}
