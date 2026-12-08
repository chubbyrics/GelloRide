import 'dart:math';

class Fix {
  const Fix(this.lat, this.lng, this.accuracy, this.time);
  final double lat;
  final double lng;
  final double accuracy;
  final DateTime time;
}

double metersBetween(double lat1, double lng1, double lat2, double lng2) {
  const earth = 6371000.0;
  double rad(double d) => d * pi / 180;
  final a =
      pow(sin(rad(lat2 - lat1) / 2), 2) +
      cos(rad(lat1)) * cos(rad(lat2)) * pow(sin(rad(lng2 - lng1) / 2), 2);
  return 2 * earth * asin(sqrt(a));
}

/// Adds up distance and waiting time from GPS fixes, ignoring GPS noise.
class TripMeter {
  static const maxAccuracyM = 30.0;
  static const minStepM = 10.0;
  static const maxSpeedMps = 42.0; // about 150 km/h
  static const waitSpeedMps = 1.4; // about 5 km/h
  static const waitAfter = Duration(seconds: 20);

  double meters = 0;
  Duration _waited = Duration.zero;
  Fix? _anchor;
  Fix? _last;

  double get km => meters / 1000;
  bool get hasSignal => _anchor != null;

  Duration get waiting {
    if (_anchor == null) return _waited;
    final still = _last!.time.difference(_anchor!.time);
    return still >= waitAfter ? _waited + still : _waited;
  }

  void add(Fix fix) {
    if (fix.accuracy > maxAccuracyM) return;
    final anchor = _anchor;
    if (anchor == null) {
      _anchor = _last = fix;
      return;
    }
    final step = metersBetween(anchor.lat, anchor.lng, fix.lat, fix.lng);
    if (step < minStepM) {
      _last = fix;
      return;
    }
    final elapsed = fix.time.difference(anchor.time);
    if (elapsed <= Duration.zero) return;
    final speed = step / (elapsed.inMilliseconds / 1000);
    if (speed > maxSpeedMps) return; // GPS jump
    meters += step;
    if (elapsed >= waitAfter && speed < waitSpeedMps) _waited += elapsed;
    _anchor = _last = fix;
  }
}
