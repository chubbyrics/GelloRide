import 'fare.dart';

enum Payment {
  cash('Cash'),
  gcash('GCash'),
  maya('Maya'),
  card('Card');

  const Payment(this.label);
  final String label;
}

enum BookingStatus {
  pending('Finding a rider'),
  accepted('Rider on the way'),
  completed('Completed'),
  cancelled('Cancelled');

  const BookingStatus(this.label);
  final String label;
}

/// The server also has "arrived" and "ongoing"; the app shows both as accepted.
BookingStatus parseStatus(String s) => BookingStatus.values.byName(
  s == 'arrived' || s == 'ongoing' ? 'accepted' : s,
);

class Booking {
  const Booking({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.customerMobile,
    required this.service,
    required this.pickup,
    required this.pickupLat,
    required this.pickupLng,
    required this.dropoff,
    required this.dropoffLat,
    required this.dropoffLng,
    required this.details,
    required this.km,
    required this.fare,
    required this.payment,
    this.status = BookingStatus.pending,
    this.driverId,
    required this.createdAt,
    this.paymentStatus = 'unpaid',
    this.rating,
    this.ratingComment = '',
  });

  final String id, customerId, customerName, customerMobile;
  final Service service;
  final String pickup, dropoff, details;
  final double pickupLat, pickupLng, dropoffLat, dropoffLng, km;
  final int fare;
  final Payment payment;
  final BookingStatus status;
  final String? driverId;
  final DateTime createdAt;

  /// unpaid, paid, or review (paid amount needs a look). Set by the server.
  final String paymentStatus;
  final int? rating;
  final String ratingComment;

  bool get isPaid => paymentStatus == 'paid';

  Booking copyWith({
    BookingStatus? status,
    String? driverId,
    int? rating,
    String? ratingComment,
  }) => Booking.fromJson({
    ...toJson(),
    if (rating != null) 'rating': rating,
    if (ratingComment != null) 'rating_comment': ratingComment,
    if (status != null) 'status': status.name,
    if (driverId != null) 'driver_id': driverId,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'customer_id': customerId,
    'customer_name': customerName,
    'customer_mobile': customerMobile,
    'service': service.name,
    'pickup': pickup,
    'pickup_lat': pickupLat,
    'pickup_lng': pickupLng,
    'dropoff': dropoff,
    'dropoff_lat': dropoffLat,
    'dropoff_lng': dropoffLng,
    'details': details,
    'km': km,
    'fare': fare,
    'payment': payment.name,
    'status': status.name,
    'driver_id': driverId,
    'created_at': createdAt.toUtc().toIso8601String(),
    'payment_status': paymentStatus,
    'rating': rating,
    'rating_comment': ratingComment,
  };

  /// A booking as the GelloRide server sends it.
  factory Booking.fromApi(Map<String, dynamic> j) => Booking(
    id: j['id'] as String,
    customerId: j['customer_id'] as String,
    customerName: (j['customer_name'] as String?) ?? '',
    customerMobile: (j['customer_mobile'] as String?) ?? '',
    service: Service.values.byName(j['service'] as String),
    pickup: j['pickup_label'] as String,
    pickupLat: (j['pickup_lat'] as num).toDouble(),
    pickupLng: (j['pickup_lng'] as num).toDouble(),
    dropoff: j['drop_label'] as String,
    dropoffLat: (j['drop_lat'] as num).toDouble(),
    dropoffLng: (j['drop_lng'] as num).toDouble(),
    details: (j['note'] as String?) ?? '',
    km: (j['km'] as num).toDouble(),
    fare: (j['fare'] as num).toInt(),
    payment: Payment.values.byName(j['payment_method'] as String),
    status: parseStatus(j['status'] as String),
    driverId: j['driver_id'] as String?,
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    paymentStatus: (j['payment_status'] as String?) ?? 'unpaid',
    rating: (j['rating'] as num?)?.toInt(),
    ratingComment: (j['rating_comment'] as String?) ?? '',
  );

  factory Booking.fromJson(Map<String, dynamic> j) => Booking(
    id: j['id'] as String,
    customerId: j['customer_id'] as String,
    customerName: j['customer_name'] as String,
    customerMobile: j['customer_mobile'] as String,
    service: Service.values.byName(j['service'] as String),
    pickup: j['pickup'] as String,
    pickupLat: (j['pickup_lat'] as num).toDouble(),
    pickupLng: (j['pickup_lng'] as num).toDouble(),
    dropoff: j['dropoff'] as String,
    dropoffLat: (j['dropoff_lat'] as num).toDouble(),
    dropoffLng: (j['dropoff_lng'] as num).toDouble(),
    details: j['details'] as String,
    km: (j['km'] as num).toDouble(),
    fare: (j['fare'] as num).toInt(),
    payment: Payment.values.byName(j['payment'] as String),
    status: BookingStatus.values.byName(j['status'] as String),
    driverId: j['driver_id'] as String?,
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    paymentStatus: (j['payment_status'] as String?) ?? 'unpaid',
    rating: (j['rating'] as num?)?.toInt(),
    ratingComment: (j['rating_comment'] as String?) ?? '',
  );
}
