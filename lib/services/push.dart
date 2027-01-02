import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../core/config.dart';
import 'api.dart';
import 'auth.dart';
import 'notify.dart';

/// Alerts that arrive even when the app is closed (Firebase Cloud Messaging).
/// Does nothing until the Firebase values are filled in in config.dart.
class Push {
  static String? _token;
  static bool _listening = false;

  /// True once this phone is registered, so the server will send its alerts.
  static bool get active => _token != null;

  static Future<void> start() async {
    if (!isOnline ||
        defaultTargetPlatform != TargetPlatform.android ||
        firebaseAppId.isEmpty) {
      return;
    }
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            apiKey: firebaseApiKey,
            appId: firebaseAppId,
            messagingSenderId: firebaseSenderId,
            projectId: firebaseProjectId,
          ),
        );
      }
      await Notify.prepare();
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      if (!_listening) {
        _listening = true;
        messaging.onTokenRefresh.listen(_save);
      }
      final token = await messaging.getToken();
      if (token != null) await _save(token);
    } catch (_) {
      // Alerts still work while the app is open.
    }
  }

  static Future<void> _save(String token) async {
    try {
      if (await Api.token() == null) return;
      await Api.call('POST', '/me/device', body: {'token': token});
      _token = token;
    } catch (_) {}
  }

  /// Call before logging out, so this phone stops getting that account's alerts.
  static Future<void> stop() async {
    final token = _token;
    _token = null;
    if (token == null) return;
    try {
      await Api.call('DELETE', '/me/device', body: {'token': token});
    } catch (_) {}
  }
}
