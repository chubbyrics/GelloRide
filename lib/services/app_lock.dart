import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fingerprint (or face) unlock for a signed-in person. The phone does the
/// checking; GelloRide never sees or stores the fingerprint itself.
class AppLock {
  static const _user = 'fingerprint_user';

  /// The app's navigator, so the lock screen can still log the person out.
  static final navigator = GlobalKey<NavigatorState>();

  /// True while the lock screen covers the app.
  static final locked = ValueNotifier<bool>(false);

  /// The signed-in account that turned fingerprint unlock on, if any.
  static String? protected;

  /// Whether this phone has a fingerprint or face already set up.
  static Future<bool> available() async {
    try {
      final auth = LocalAuthentication();
      return await auth.isDeviceSupported() &&
          (await auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Shows the phone's own prompt. The phone PIN or pattern also works, so
  /// nobody is shut out by a wet or cut finger.
  static Future<bool> ask(String reason) async {
    try {
      return await LocalAuthentication().authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(stickyAuth: true),
      );
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isOn(String userId) async =>
      (await SharedPreferences.getInstance()).getString(_user) == userId;

  /// Locks the app when it opens, if this account asked for it.
  static Future<void> start(String userId) async {
    if (!await isOn(userId)) return;
    protected = userId;
    locked.value = true;
  }

  static Future<bool> turnOn(String userId) async {
    if (!await ask('Confirm your fingerprint to turn on unlock')) return false;
    await (await SharedPreferences.getInstance()).setString(_user, userId);
    protected = userId;
    return true;
  }

  static Future<void> turnOff() async {
    protected = null;
    locked.value = false;
    await (await SharedPreferences.getInstance()).remove(_user);
  }

  /// True only the first time, so each account is offered it once.
  static Future<bool> shouldOffer(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('fingerprint_asked_$userId') == true) return false;
    if (await isOn(userId) || !await available()) return false;
    await prefs.setBool('fingerprint_asked_$userId', true);
    return true;
  }
}
