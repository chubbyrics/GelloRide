import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/booking.dart';
import 'auth.dart';

/// Bookings are stored online, with a saved copy for viewing offline.
/// In demo mode they only exist on this phone.
class Bookings {
  static const _local = 'bookings';
  static const _timeout = Duration(seconds: 12);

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

  static Future<void> create(Booking booking) async {
    if (!isOnline) {
      return _write(_local, [booking, ...await _read(_local)]);
    }
    // The server sets the id, owner, status and time.
    final row = booking.toJson()
      ..remove('id')
      ..remove('customer_id')
      ..remove('status')
      ..remove('driver_id')
      ..remove('created_at');
    await db.from('bookings').insert(row).timeout(_timeout);
  }

  static Future<({List<Booking> items, bool offline})> list(
    Session session,
  ) async {
    if (!isOnline) {
      final items = (await _read(_local))
          .where(
            (b) => switch (session.role) {
              Role.customer => b.customerId == session.id,
              Role.driver =>
                b.status == BookingStatus.pending || b.driverId == session.id,
              Role.admin => true,
            },
          )
          .toList();
      return (items: items, offline: false);
    }
    final cache = 'cache:${session.id}';
    try {
      final rows = await db
          .from('bookings')
          .select()
          .order('created_at', ascending: false)
          .limit(100)
          .timeout(_timeout);
      final items = [for (final r in rows) Booking.fromJson(r)];
      await _write(cache, items);
      return (items: items, offline: false);
    } catch (_) {
      return (items: await _read(cache), offline: true);
    }
  }

  static Future<void> _change(
    String id,
    String rpc,
    BookingStatus status, {
    String? driverId,
  }) async {
    if (isOnline) {
      await db.rpc<void>(rpc, params: {'booking_id': id}).timeout(_timeout);
      return;
    }
    await _write(_local, [
      for (final b in await _read(_local))
        b.id == id ? b.copyWith(status: status, driverId: driverId) : b,
    ]);
  }

  static Future<void> accept(String id, Session driver) => _change(
    id,
    'accept_booking',
    BookingStatus.accepted,
    driverId: driver.id,
  );

  static Future<void> complete(String id) =>
      _change(id, 'complete_booking', BookingStatus.completed);

  static Future<void> cancel(String id) =>
      _change(id, 'cancel_booking', BookingStatus.cancelled);
}
