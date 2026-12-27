import 'api.dart';
import 'auth.dart';

/// The first-ride promo for new passengers. The server decides who gets it and
/// takes the discount off the booking; the app only shows it, using the same
/// rounding as the server.
class Promo {
  const Promo({required this.pct, required this.max});

  final int pct;
  final int max;

  /// Pesos off a trip that would cost [gross].
  int discount(int gross) {
    final d = (gross * pct / 100).round();
    return d > max ? max : d;
  }

  /// The promo if this passenger can still use it, otherwise null (also null when offline).
  static Future<Promo?> load() async {
    if (!isOnline) return null;
    try {
      final r = await Api.call('GET', '/promo') as Map;
      if (r['eligible'] != true) return null;
      return Promo(
        pct: (r['pct'] as num).toInt(),
        max: (r['max'] as num).toInt(),
      );
    } catch (_) {
      return null;
    }
  }
}
