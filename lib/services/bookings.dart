import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/booking.dart';
import 'api.dart';
import 'auth.dart';
import 'geo.dart';

/// Bookings live on the GelloRide server (PostgreSQL).
/// In demo mode they only exist on this phone.
class Bookings {
  static const _local = 'bookings';

  static Future<List<Booking>> _read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final s in prefs.getStringList(key) ?? const <String>[])
        Booking.fromJson(jsonDecode(s) as Map<String, dynamic>),
    ];
  }

  static Future<void> _write(String key, List<Booking> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, [
      for (final b in items) jsonEncode(b.toJson()),
    ]);
  }

  /// Sends the booking to the server, which works out the fare itself.
  /// Returns the new booking's id.
  static Future<String> create(Booking booking, {String? key}) async {
    if (!isOnline) {
      await _write(_local, [booking, ...await _read(_local)]);
      return booking.id;
    }
    final row = await Api.call(
      'POST',
      '/bookings',
      body: {
        'service': booking.service.name,
        'km': booking.km,
        'stores': booking.stores,
        'pickup': {
          'label': booking.pickup,
          'lat': booking.pickupLat,
          'lng': booking.pickupLng,
        },
        'drop': {
          'label': booking.dropoff,
          'lat': booking.dropoffLat,
          'lng': booking.dropoffLng,
        },
        'note': booking.details,
        'paymentMethod': booking.payment.name,
        'idempotencyKey': key ?? booking.id,
      },
    ) as Map;
    return row['id'] as String;
  }

  /// One booking as the server has it now.
  static Future<Booking> get(String id) async => Booking.fromApi(
    Map<String, dynamic>.from(await Api.call('GET', '/bookings/$id') as Map),
  );

  /// The customer changes a trip. Only what is passed changes. The server
  /// works out the new fare and refuses what is no longer allowed.
  static Future<Booking> edit(
    String id, {
    Place? pickup,
    Place? drop,
    double? km,
    String? note,
    Payment? payment,
  }) async {
    Map<String, Object> pt(Place p) => {
      'label': p.name,
      'lat': p.point.latitude,
      'lng': p.point.longitude,
    };
    final row = await Api.call(
      'PATCH',
      '/bookings/$id',
      body: {
        if (pickup != null) 'pickup': pt(pickup),
        if (drop != null) 'drop': pt(drop),
        if (km != null) 'km': km,
        if (note != null) 'note': note,
        if (payment != null) 'paymentMethod': payment.name,
      },
    ) as Map;
    return Booking.fromApi(Map<String, dynamic>.from(row));
  }

  /// Driver steps: 'arrived', 'ongoing' (start the trip) or 'completed'.
  static Future<void> step(String id, String status) async {
    await Api.call('POST', '/bookings/$id/status', body: {'status': status});
  }

  /// The customer rates the rider once, after the trip is completed.
  static Future<void> rate(String id, int stars, String comment) async {
    if (isOnline) {
      await Api.call(
        'POST',
        '/bookings/$id/rate',
        body: {'rating': stars, 'comment': comment.trim()},
      );
      return;
    }
    await _write(_local, [
      for (final b in await _read(_local))
        b.id == id
            ? b.copyWith(rating: stars, ratingComment: comment.trim())
            : b,
    ]);
  }

  /// Drivers only see waiting bookings while they are online.
  static Future<({List<Booking> items, bool offline})> list(
    Session session, {
    bool driverOnline = true,
  }) async {
    if (!isOnline) {
      final items = (await _read(_local))
          .where(
            (b) => switch (session.role) {
              Role.customer => b.customerId == session.id,
              Role.driver =>
                (b.status == BookingStatus.pending && driverOnline) ||
                    b.driverId == session.id,
              Role.admin => true,
            },
          )
          .toList();
      return (items: items, offline: false);
    }
    try {
      final own = await Api.call('GET', '/bookings') as List;
      final open = session.role == Role.driver && driverOnline
          ? await Api.call('GET', '/bookings/open') as List
          : const [];
      final byId = <String, Booking>{
        for (final j in [...own, ...open])
          (j as Map)['id'] as String: Booking.fromApi(
            Map<String, dynamic>.from(j),
          ),
      };
      final items = byId.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return (items: items, offline: false);
    } on ApiError catch (e) {
      if (e.offline) return (items: <Booking>[], offline: true);
      rethrow;
    }
  }

  static Future<void> _change(
    String id,
    BookingStatus status, {
    required Set<BookingStatus> from,
    String? driverId,
    String? reason,
  }) async {
    if (isOnline) {
      if (status == BookingStatus.cancelled) {
        await Api.call(
          'POST',
          '/bookings/$id/cancel',
          body: {'reason': reason ?? 'Cancelled'},
        );
      } else if (status == BookingStatus.accepted) {
        await Api.call('POST', '/bookings/$id/accept');
      } else {
        await Api.call(
          'POST',
          '/bookings/$id/status',
          body: {'status': status.name},
        );
      }
      return;
    }
    await _write(_local, [
      for (final b in await _read(_local))
        b.id == id ? b.copyWith(status: status, driverId: driverId) : b,
    ]);
  }

  static Future<void> accept(String id, Session driver) => _change(
    id,
    BookingStatus.accepted,
    from: {BookingStatus.pending},
    driverId: driver.id,
  );

  static Future<void> complete(String id) =>
      _change(id, BookingStatus.completed, from: {BookingStatus.accepted});

  static Future<void> cancel(String id, {String? reason}) => _change(
    id,
    BookingStatus.cancelled,
    from: {BookingStatus.pending, BookingStatus.accepted},
    reason: reason,
  );
}
