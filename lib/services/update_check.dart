import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'auth.dart';
import 'safety.dart';

/// Asks the server which app version is the oldest that may still run.
class UpdateCheck {
  /// The store page to send the person to, or null when this app is up to date
  /// (or the check could not be done, which never blocks anyone).
  static Future<String?> mustUpdate() async {
    if (!isOnline) return null;
    try {
      final r = await Api.call(
        'GET',
        '/public/app-config',
      ).timeout(const Duration(seconds: 8)) as Map;
      final min = r['minVersion'] as String? ?? '0.0.0';
      if (_older(appVersion, min)) {
        return r['updateUrl'] as String? ?? '';
      }
    } catch (_) {}
    return null;
  }

  /// True when version [a] is older than version [b] ("0.11.0" < "0.12.0").
  static bool _older(String a, String b) {
    List<int> parts(String v) =>
        v.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
      if (p != q) return p < q;
    }
    return false;
  }

  static Future<void> open(String url) async {
    if (url.isEmpty) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}
