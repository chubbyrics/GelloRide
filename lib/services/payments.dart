import 'package:cloud_functions/cloud_functions.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/booking.dart';
import '../core/config.dart';
import 'auth.dart';

/// Online payments through PayMongo (GCash, Maya, card).
/// The secret keys stay on the server; see functions/index.js.
class Payments {
  static bool get usesPayMongo => payMongoEnabled && isOnline;

  /// Methods the customer can choose in the app right now.
  static List<Payment> get methods => [
    for (final p in Payment.values)
      if (p != Payment.card || usesPayMongo) p,
  ];

  /// True when [p] is paid in the app instead of handed to the rider.
  static bool isOnlineMethod(Payment p) => usesPayMongo && p != Payment.cash;

  /// Opens PayMongo's secure payment page. Returns an error message, or null.
  static Future<String?> pay(String bookingId, Payment method) async {
    try {
      final result =
          await FirebaseFunctions.instanceFor(region: functionsRegion)
              .httpsCallable('createPayment')
              .call<Object?>({'bookingId': bookingId, 'method': method.name})
              .timeout(const Duration(seconds: 30));
      final url = (result.data as Map)['url'] as String;
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      return opened ? null : 'Could not open the payment page.';
    } on FirebaseFunctionsException catch (e) {
      return e.message ?? 'Could not start the payment.';
    } catch (_) {
      return 'Could not start the payment. Check your internet.';
    }
  }
}
