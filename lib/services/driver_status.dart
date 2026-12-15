import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'auth.dart';

/// Whether the driver is accepting bookings, and whether an admin approved them.
class DriverStatus {
  static final online = ValueNotifier<bool>(false);

  /// pending, approved or suspended. Demo mode is always approved.
  static final approval = ValueNotifier<String>('approved');

  static Future<void> load(Session s) async {
    var value = false;
    if (isOnline) {
      try {
        final j = await Api.call('GET', '/driver/me') as Map;
        value = j['online'] == true;
        approval.value = (j['status'] as String?) ?? 'pending';
      } catch (_) {
        value = online.value;
      }
    } else {
      final prefs = await SharedPreferences.getInstance();
      value = prefs.getBool('online:${s.id}') ?? false;
    }
    online.value = value;
  }

  static Future<void> set(Session s, bool value) async {
    if (isOnline) {
      await Api.call('PUT', '/driver/online', body: {'online': value});
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('online:${s.id}', value);
    }
    online.value = value;
  }
}
