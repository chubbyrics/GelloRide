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
    this.rawStatus = '',
    this.driverName = '',
    this.driverPlate = '',
    this.driverVehicle = '',
    this.driverColor = '',
    this.driverRating,
    this.tripKm = 0,
    this.stores = 1,
    this.serviceFee = 0,
    this.discount = 0,
    this.startedAt,
    this.lastMsgId,
    this.lastMsgSender,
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

  // Extra detail the server sends (empty in demo mode).
  /// pending, accepted, arrived, ongoing, completed or cancelled.
  final String rawStatus;
  final String driverName, driverPlate, driverVehicle, driverColor;
  final double? driverRating;

  /// Distance driven since the trip started, kept by the server.
  final double tripKm;

  /// Pabili: number of shops (service fee is per shop).
  final int stores;

  /// Part of [fare] that is the GelloRide service fee (shown on the receipt).
  final int serviceFee;

  /// First-ride promo already taken off [fare] (GelloRide pays it).
  final int discount;
  final DateTime? startedAt;

  /// Last chat message id and who sent it, for the unread dot.
  final int? lastMsgId;
  final String? lastMsgSender;

  bool get riderArrived => rawStatus == 'arrived';
  bool get tripStarted => rawStatus == 'ongoing';

  /// The status as the customer or rider should read it.
  String get statusLabel => switch (rawStatus) {
    'arrived' => 'Rider has arrived',
    'ongoing' => 'On the trip',
    _ => status.label,
  };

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
    'stores': stores,
    'service_fee': serviceFee,
    'discount': discount,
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
    rawStatus: j['status'] as String,
    driverName: (j['driver_name'] as String?) ?? '',
    driverPlate: (j['driver_plate'] as String?) ?? '',
    driverVehicle: (j['driver_vehicle'] as String?) ?? '',
    driverColor: (j['driver_color'] as String?) ?? '',
    tripKm: (j['trip_km'] as num?)?.toDouble() ?? 0,
    stores: (j['stores'] as num?)?.toInt() ?? 1,
    serviceFee: (j['service_fee'] as num?)?.toInt() ?? 0,
    discount: (j['discount'] as num?)?.toInt() ?? 0,
    startedAt: j['started_at'] == null
        ? null
        : DateTime.parse(j['started_at'] as String).toLocal(),
    driverRating: (j['driver_rating'] as num?)?.toDouble(),
    lastMsgId: (j['last_msg_id'] as num?)?.toInt(),
    lastMsgSender: j['last_msg_sender'] as String?,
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
    stores: (j['stores'] as num?)?.toInt() ?? 1,
    serviceFee: (j['service_fee'] as num?)?.toInt() ?? 0,
    discount: (j['discount'] as num?)?.toInt() ?? 0,
    payment: Payment.values.byName(j['payment'] as String),
    status: BookingStatus.values.byName(j['status'] as String),
    driverId: j['driver_id'] as String?,
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    paymentStatus: (j['payment_status'] as String?) ?? 'unpaid',
    rating: (j['rating'] as num?)?.toInt(),
    ratingComment: (j['rating_comment'] as String?) ?? '',
  );
}
