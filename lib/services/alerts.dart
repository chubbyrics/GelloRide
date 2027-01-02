import 'dart:async';

import 'package:flutter/material.dart';

import '../core/booking.dart';
import 'auth.dart';
import 'bookings.dart';
import 'driver_status.dart';
import 'notify.dart';
import 'push.dart';

/// Watches the signed-in person's bookings and makes the phone beep when
/// something happens: a new job, a rider accepting or arriving, a new chat
/// message. Works while the app is open or recently minimised. When it is closed
/// or minimised, [Push] alerts come from the server instead.
class AlertWatcher extends StatefulWidget {
  const AlertWatcher({super.key, required this.session, required this.child});
  final Session session;
  final Widget child;

  /// The booking whose chat is on screen, so it does not also beep.
  static String? openChat;

  @override
  State<AlertWatcher> createState() => _AlertWatcherState();
}

class _AlertWatcherState extends State<AlertWatcher> {
  Timer? _timer;
  Map<String, Booking>? _last;
  bool _loading = false;
  bool? _wasOnline;

  @override
  void initState() {
    super.initState();
    if (!isOnline) return;
    Notify.prepare();
    Push.start();
    _check();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_loading) return;
    _loading = true;
    try {
      final driver = widget.session.role == Role.driver;
      final online = DriverStatus.online.value;
      final result = await Bookings.list(widget.session, driverOnline: online);
      if (result.offline || !mounted) return;
      final now = {for (final b in result.items) b.id: b};
      final before = _last;
      _last = now;
      // Going online shows jobs already waiting: that is worth a beep too.
      final cameOnline = _wasOnline == false && online;
      _wasOnline = online;
      if (before == null) return;
      // In the background the server's push already alerts: do not beep twice.
      final state = WidgetsBinding.instance.lifecycleState;
      if (Push.active && state != null && state != AppLifecycleState.resumed) {
        return;
      }
      for (final b in now.values) {
        _compare(before[b.id], b, driver, cameOnline);
      }
    } catch (_) {
      // No internet for a moment: try again on the next tick.
    } finally {
      _loading = false;
    }
  }

  void _compare(Booking? old, Booking b, bool driver, bool cameOnline) {
    final mine = driver ? b.driverId == widget.session.id : true;
    if (driver &&
        b.rawStatus == 'pending' &&
        (old == null || cameOnline) &&
        DriverStatus.online.value) {
      Notify.alert(
        'New booking!',
        '${b.service.label} from ${b.pickup} · ₱${b.fare}',
      );
      return;
    }
    if (old == null || !mine) return;
    if (old.rawStatus != b.rawStatus) {
      if (!driver && b.rawStatus == 'accepted') {
        Notify.alert('Rider found!', 'A rider accepted your booking.');
      } else if (!driver && b.rawStatus == 'arrived') {
        Notify.alert(
          'Your rider has arrived',
          b.service.name == 'pabili'
              ? 'Your rider is at the shop.'
              : 'Your rider is at the pickup.',
        );
      } else if (!driver && b.rawStatus == 'pending') {
        Notify.alert('Finding another rider', 'Your rider gave up the job.');
      } else if (driver && b.rawStatus == 'cancelled') {
        Notify.alert('Booking cancelled', 'The customer cancelled the job.');
      }
    }
    if ((b.lastMsgId ?? 0) > (old.lastMsgId ?? 0) &&
        b.lastMsgSender != widget.session.id &&
        AlertWatcher.openChat != b.id) {
      Notify.alert(
        'New message',
        driver
            ? 'Your customer sent you a message.'
            : 'Your rider sent you a message.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
