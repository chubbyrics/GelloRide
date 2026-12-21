import 'package:url_launcher/url_launcher.dart';

import '../core/booking.dart';
import '../core/config.dart';
import 'api.dart';
import 'auth.dart';

/// Online payments through PayMongo (GCash, Maya, card).
/// The secret keys stay on the server; see api/README.md.
class Payments {
  static bool get usesPayMongo => payMongoEnabled && isOnline;

  /// Methods the customer can choose in the app right now.
  static List<Payment> get methods => [
    for (final p in Payment.values)
      if (cashOnly ? p == Payment.cash : (p != Payment.card || usesPayMongo)) p,
  ];

  /// True when [p] is paid in the app instead of handed to the rider.
  static bool isOnlineMethod(Payment p) => usesPayMongo && p != Payment.cash;

  /// Opens PayMongo's secure payment page. Returns an error message, or null.
  static Future<String?> pay(String bookingId, Payment method) async {
    try {
      final result = await Api.call(
        'POST',
        '/payments/checkout',
        body: {'bookingId': bookingId, 'method': method.name},
        timeout: const Duration(seconds: 30),
      ) as Map;
      final opened = await launchUrl(
        Uri.parse(result['url'] as String),
        mode: LaunchMode.externalApplication,
      );
      return opened ? null : 'Could not open the payment page.';
    } on ApiError catch (e) {
      return e.message;
    } catch (_) {
      return 'Could not start the payment. Check your internet.';
    }
  }
}
