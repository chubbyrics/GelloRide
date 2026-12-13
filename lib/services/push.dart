import 'package:firebase_messaging/firebase_messaging.dart';

import 'auth.dart';

/// Push alerts. The server sends to these topics (see functions/index.js).
class Push {
  static Future<void> _topic(String name, bool on) async {
    if (!isOnline) return;
    try {
      final m = FirebaseMessaging.instance;
      on ? await m.subscribeToTopic(name) : await m.unsubscribeFromTopic(name);
    } catch (_) {
      // Alerts are a convenience; never break the app over them.
    }
  }

  static Future<void> join(Session s) async {
    if (!isOnline) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
    } catch (_) {}
    switch (s.role) {
      case Role.customer:
        await _topic('customer_${s.id}', true);
      case Role.driver:
        await _topic('driver_${s.id}', true);
      case Role.admin:
        break;
    }
  }

  static Future<void> driverOnline(bool on) => _topic('drivers', on);

  static Future<void> leave(String? uid) async {
    if (uid == null) return;
    await _topic('customer_$uid', false);
    await _topic('driver_$uid', false);
    await _topic('drivers', false);
  }
}
