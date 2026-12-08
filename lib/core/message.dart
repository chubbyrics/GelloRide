import 'fare.dart';

String bookingMessage({
  required Service service,
  required String name,
  required String pickup,
  required String pickupPin,
  required String dropoff,
  required String dropoffPin,
  required String details,
  double? km,
  int? fare,
}) {
  final lines = [
    'GelloRide booking: ${service.label.toUpperCase()}',
    if (name.isNotEmpty) 'Name: $name',
    '${service == Service.pabili ? 'Buy at' : 'Pickup'}: $pickup',
    'Map: $pickupPin',
    '${service == Service.pabili ? 'Deliver to' : 'Drop-off'}: $dropoff',
    'Map: $dropoffPin',
    if (details.isNotEmpty) 'Details: $details',
    if (km != null) 'Distance: ${km.toStringAsFixed(1)} km',
    if (fare != null)
      'Estimated fare: PHP $fare${service == Service.pabili ? ' (items not included)' : ''}',
  ];
  return lines.join('\n');
}
