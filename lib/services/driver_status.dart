import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth.dart';
import 'push.dart';

/// Whether the driver is accepting bookings.
class DriverStatus {
  static final online = ValueNotifier<bool>(false);

  static Future<void> load(Session s) async {
    var value = false;
    if (isOnline) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('users')
            .doc(s.id)
            .get()
            .timeout(const Duration(seconds: 10));
        value = snap.data()?['online'] == true;
      } catch (_) {
        value = online.value;
      }
    } else {
      final prefs = await SharedPreferences.getInstance();
      value = prefs.getBool('online:${s.id}') ?? false;
    }
    online.value = value;
    await Push.driverOnline(value);
  }

  static Future<void> set(Session s, bool value) async {
    if (isOnline) {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(s.id)
          .update({'online': value})
          .timeout(const Duration(seconds: 12));
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('online:${s.id}', value);
    }
    online.value = value;
    await Push.driverOnline(value);
  }
}
