import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Phone notifications while the app is open or in the background:
/// "Rider found" and a live fare meter that stays on the lock screen.
/// Everything is wrapped so a missing permission never breaks a trip.
///
/// A real Dynamic Island / Live Activity on iPhone needs a native add-on and
/// an iOS build. This ongoing notification is the Android version of it.
class Notify {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static const _foundId = 1;
  static const _meterId = 2;

  static Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    _ready = true;
  }

  static Future<void> riderFound(String body) async {
    try {
      await _init();
      await _plugin.show(
        _foundId,
        'Rider found!',
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'rider',
            'Rider updates',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    } catch (_) {}
  }

  /// One quiet notification that updates in place during the trip.
  static Future<void> meter(String fare, String detail) async {
    try {
      await _init();
      await _plugin.show(
        _meterId,
        'Fare meter $fare',
        detail,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'meter',
            'Trip fare meter',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            onlyAlertOnce: true,
            showWhen: false,
            category: AndroidNotificationCategory.progress,
          ),
          iOS: DarwinNotificationDetails(
            presentSound: false,
            presentAlert: false,
          ),
        ),
      );
    } catch (_) {}
  }

  static Future<void> clearMeter() async {
    try {
      await _plugin.cancel(_meterId);
    } catch (_) {}
  }
}
