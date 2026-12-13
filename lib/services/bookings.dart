import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/booking.dart';
import 'auth.dart';

/// Bookings live in Firestore (which also keeps a copy for viewing offline).
/// In demo mode they only exist on this phone.
class Bookings {
  static const _local = 'bookings';
  static const _timeout = Duration(seconds: 12);

  static CollectionReference<Map<String, dynamic>> get _col =>
      FirebaseFirestore.instance.collection('bookings');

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

  static Booking _fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final j = d.data();
    final stamp = j['created_at'];
    final created = stamp is Timestamp ? stamp.toDate() : DateTime.now();
    return Booking.fromJson({
      ...j,
      'id': d.id,
      'created_at': created.toUtc().toIso8601String(),
    });
  }

  /// Online bookings are written with a transaction, so they fail cleanly
  /// when there is no internet instead of being sent later by surprise.
  /// Returns the new booking's id.
  static Future<String> create(Booking booking) async {
    if (!isOnline) {
      await _write(_local, [booking, ...await _read(_local)]);
      return booking.id;
    }
    final row = booking.toJson()
      ..remove('id')
      ..remove('payment_status')
      ..remove('rating')
      ..remove('rating_comment')
      ..['customer_id'] = firebaseAuth.currentUser!.uid
      ..['status'] = 'pending'
      ..['driver_id'] = null
      ..['created_at'] = FieldValue.serverTimestamp();
    final ref = _col.doc();
    await FirebaseFirestore.instance
        .runTransaction((tx) async => tx.set(ref, row))
        .timeout(_timeout);
    return ref.id;
  }

  /// The customer rates the rider once, after the trip is completed.
  static Future<void> rate(String id, int stars, String comment) async {
    if (isOnline) {
      await _col
          .doc(id)
          .update({'rating': stars, 'rating_comment': comment.trim()})
          .timeout(_timeout);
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
      final queries = switch (session.role) {
        Role.customer => [_col.where('customer_id', isEqualTo: session.id)],
        Role.driver => [
          if (driverOnline)
            _col.where('status', isEqualTo: 'pending').limit(100),
          _col.where('driver_id', isEqualTo: session.id),
        ],
        Role.admin => [_col.orderBy('created_at', descending: true).limit(100)],
      };
      final snaps = await Future.wait([for (final q in queries) q.get()])
          .timeout(_timeout);
      final byId = <String, Booking>{
        for (final s in snaps)
          for (final d in s.docs) d.id: _fromDoc(d),
      };
      final items = byId.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return (items: items, offline: snaps.any((s) => s.metadata.isFromCache));
    } on TimeoutException {
      return (items: <Booking>[], offline: true);
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        return (items: <Booking>[], offline: true);
      }
      rethrow;
    }
  }

  static Future<void> _change(
    String id,
    BookingStatus status, {
    required Set<BookingStatus> from,
    String? driverId,
  }) async {
    if (isOnline) {
      final ref = _col.doc(id);
      await FirebaseFirestore.instance
          .runTransaction((tx) async {
            final snap = await tx.get(ref);
            final current = snap.data()?['status'];
            if (!snap.exists || !from.any((s) => s.name == current)) {
              throw StateError('Booking is no longer available');
            }
            tx.update(ref, {
              'status': status.name,
              if (driverId != null) 'driver_id': driverId,
            });
          })
          .timeout(_timeout);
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

  static Future<void> cancel(String id) => _change(
    id,
    BookingStatus.cancelled,
    from: {BookingStatus.pending, BookingStatus.accepted},
  );
}
